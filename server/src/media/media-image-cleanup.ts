import { sql, type Kysely, type Transaction } from 'kysely';
import type { Database, MediaTable } from '../database/schema';
import { mediaHasNoEntryReferencesCondition } from '../entries/entry-access';
import { lockImageJob, type ImageJobClaim } from './media-image-queue';
import { completeQuarantineCleanup } from './media-image-result';
import {
  deleteImageObject,
  deleteImageThumbnailObject,
  deleteQuarantineObject,
} from './media-quarantine-delete';

export type ImageCleanupExecutionResult =
  | { outcome: 'CLEANED' }
  | { outcome: 'LEASE_LOST' }
  | { outcome: 'STATE_CONFLICT' };

export type ImageCleanupMode = 'READY' | 'FAILED' | 'LATE_RESIDUE';

type CleanupPlan =
  | {
      outcome: 'READY';
      media: MediaTable;
      deleteThumbnailResidue: boolean;
    }
  | { outcome: 'FAILED'; media: MediaTable }
  | { outcome: 'LATE_RESIDUE'; media: MediaTable }
  | { outcome: 'LEASE_LOST' }
  | { outcome: 'STATE_CONFLICT' };

// 清理只在两个短事务中锁定媒体与任务，对象存储请求放在事务之间，避免删除
// 等待期间持有行锁。两个事务都用 lockImageJob 复核归属、状态、次数、租约、
// 到期时间与回收站；任一项丢失都不写回任务。
export async function executeImageCleanup(
  database: Kysely<Database>,
  claim: ImageJobClaim,
): Promise<ImageCleanupExecutionResult> {
  const plan = await database
    .transaction()
    .execute((transaction) => planCleanup(transaction, claim));

  if (plan.outcome === 'LEASE_LOST') {
    return { outcome: 'LEASE_LOST' };
  }
  if (plan.outcome === 'STATE_CONFLICT') {
    return { outcome: 'STATE_CONFLICT' };
  }

  if (plan.outcome === 'READY') {
    // READY 的隔离副本已经完成使命，正式图片和有效缩略图都不能删。缩略图
    // 最终失败且没有记录键时，固定键位置可能有 PUT 成功但写回失败的残留；
    // 只在该媒体没有任何 entry_media 引用（含墓碑引用）时清理。
    await deleteQuarantineObject(plan.media.notebook_id, plan.media.id);
    if (plan.deleteThumbnailResidue) {
      await deleteImageThumbnailObject(plan.media.notebook_id, plan.media.id);
    }
  } else if (plan.outcome === 'LATE_RESIDUE') {
    // 迟到 PUT 交接只清理固定键上的正式图片与缩略图残留。隔离原件及其
    // 取消/过期宽限仍由 DELETE_MEDIA 负责，这里不能提前删除。
    await deleteImageObject(plan.media.notebook_id, plan.media.id);
    await deleteImageThumbnailObject(plan.media.notebook_id, plan.media.id);
  } else {
    // 媒体最终校验失败后保留原 object_key 供查询，但正式图片与缩略图都从未
    // 发布。三类固定键都可能存在残留；只有完全没有引用时才允许删除，且
    // 引用判断包含只由墓碑日记留下的 entry_media 记录。
    await deleteQuarantineObject(plan.media.notebook_id, plan.media.id);
    await deleteImageObject(plan.media.notebook_id, plan.media.id);
    await deleteImageThumbnailObject(plan.media.notebook_id, plan.media.id);
  }

  const final = await database.transaction().execute(async (transaction) => {
    const media = await lockImageJob(transaction, claim);
    if (!media) {
      return 'LEASE_LOST' as const;
    }
    if (imageCleanupMode(media) === undefined) {
      return 'STATE_CONFLICT' as const;
    }

    // 只写任务终态，不改媒体状态、版本或失败码；失败媒体保持 FAILED 和原
    // 安全错误码，缩略图失败也保持原缩略图状态。
    const completed = await completeQuarantineCleanup(transaction, claim);
    return completed.outcome === 'APPLIED'
      ? ('CLEANED' as const)
      : ('LEASE_LOST' as const);
  });

  return { outcome: final };
}

async function planCleanup(
  transaction: Transaction<Database>,
  claim: ImageJobClaim,
): Promise<CleanupPlan> {
  const media = await lockImageJob(transaction, claim);
  if (!media) {
    return { outcome: 'LEASE_LOST' };
  }

  const mode = imageCleanupMode(media);
  if (mode === undefined) {
    return { outcome: 'STATE_CONFLICT' };
  }

  if (mode === 'READY') {
    const deleteThumbnailResidue =
      media.thumb_status === 'FAILED' &&
      media.thumbnail_key === null &&
      (await hasNoEntryReferences(transaction, media));

    return { outcome: 'READY', media, deleteThumbnailResidue };
  }

  // FAILED 与迟到 PUT 交接（DELETING/DELETED）都只能在完全没有引用时
  // 删除固定键残留；引用判断包含只由墓碑日记留下的 entry_media 记录。
  if (!(await hasNoEntryReferences(transaction, media))) {
    return { outcome: 'STATE_CONFLICT' };
  }
  if (mode === 'FAILED') {
    return { outcome: 'FAILED', media };
  }
  return { outcome: 'LATE_RESIDUE', media };
}

// 执行、失败重试和过期租约恢复共用这一状态判断：媒体最终失败，正式图片
// READY 且缩略图已经 READY 或最终 FAILED，或已进入取消/过期删除流程
// （DELETING/DELETED），其固定键可能留有迟到 PUT 交接的正式图片或缩略图。
// 缩略图 PENDING 时隔离原件仍需供缩略图任务读取，不能清理。
export function imageCleanupMode(
  media: MediaTable,
): ImageCleanupMode | undefined {
  if (media.status === 'FAILED') {
    return 'FAILED';
  }
  if (
    media.status === 'READY' &&
    (media.thumb_status === 'READY' || media.thumb_status === 'FAILED')
  ) {
    return 'READY';
  }
  if (media.status === 'DELETING' || media.status === 'DELETED') {
    return 'LATE_RESIDUE';
  }
  return undefined;
}

// 任一 entry_media 引用都算已绑定，包括只由墓碑日记留下的引用。
async function hasNoEntryReferences(
  transaction: Transaction<Database>,
  media: MediaTable,
): Promise<boolean> {
  const result = await sql<{ no_references: boolean }>`
    SELECT ${mediaHasNoEntryReferencesCondition(
      sql`${media.id}`,
      sql`${media.notebook_id}`,
    )} AS no_references
  `.execute(transaction);

  return result.rows[0].no_references;
}
