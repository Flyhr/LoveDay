import { createHmac, hkdfSync } from 'node:crypto';
import { sql, type Transaction } from 'kysely';
import {
  idempotencyConflict,
  notFound,
  versionConflict,
} from '../common/api-error';
import { lockIdempotencyKey } from '../common/idempotency-lock';
import { readBase64Key } from '../common/keys';
import type { Database, MediaTable } from '../database/schema';
import { lockMediaUploadAccess } from '../notebooks/media-upload-access';
import type { Media } from './media.dto';

export type MediaMutationAction = 'COMPLETE' | 'DELETE';

export interface MediaMutationRequest {
  userId: string;
  key: string;
  mediaId: string;
  version: number;
  action: MediaMutationAction;
}

// 内部锁定结果直接复用表声明的列，保留数据库原始类型供校验使用。
export type LockedMedia = Pick<
  MediaTable,
  | 'id'
  | 'notebook_id'
  | 'kind'
  | 'mime_type'
  | 'size_bytes'
  | 'checksum_sha256'
  | 'status'
  | 'version'
  | 'created_at'
>;

export type MediaMutationLock =
  | { replayed: true; media: Media }
  | { replayed: false; requestHash: string; media: LockedMedia };

// complete 与 DELETE 共用同一指纹域，动作参与摘要，同键跨动作必然冲突。
const FINGERPRINT_DOMAIN = 'loveday-media-mutation-idempotency:v1';

// 锁顺序与上传初始化一致：幂等 advisory lock、用户、可写本、幂等行、媒体行。
// 上传人预查不锁媒体；权限、回收站、版本和重放判定都只使用取锁后的数据。
// 本函数不发起网络请求；complete 的 HEAD 须在提交预检事务后另开事务重复调用。
export async function lockMediaMutation(
  transaction: Transaction<Database>,
  request: MediaMutationRequest,
): Promise<MediaMutationLock> {
  const { userId, key, mediaId, version, action } = request;
  await lockIdempotencyKey(transaction, userId, key);

  const target = await transaction
    .selectFrom('media')
    .select('notebook_id')
    .where('id', '=', mediaId)
    .where('uploader_user_id', '=', userId)
    .executeTakeFirst();
  if (!target) {
    throw notFound();
  }

  await lockMediaUploadAccess(transaction, userId, target.notebook_id);

  const existing = await transaction
    .selectFrom('idempotency_keys')
    .select(['request_hash', 'response_status', 'response_body'])
    .where('user_id', '=', userId)
    .where('key', '=', key)
    .forUpdate()
    .executeTakeFirst();

  const media = await transaction
    .selectFrom('media')
    .select([
      'id',
      'notebook_id',
      'kind',
      'mime_type',
      'size_bytes',
      'checksum_sha256',
      'status',
      'version',
      'created_at',
    ])
    .where('id', '=', mediaId)
    .where('uploader_user_id', '=', userId)
    .where('notebook_id', '=', target.notebook_id)
    .where(({ not, exists, selectFrom }) =>
      not(
        exists(
          selectFrom('media_recycle_bin')
            .select('media_id')
            .whereRef('media_recycle_bin.media_id', '=', 'media.id'),
        ),
      ),
    )
    .forUpdate()
    .executeTakeFirst();
  if (!media) {
    throw notFound();
  }

  const requestHash = fingerprint(action, mediaId, version);

  if (existing) {
    // 锁后按同一行的数据库时间判定是否仍活跃；等于截止时间按过期处理。
    const { active } = await transaction
      .selectFrom('idempotency_keys')
      .select(sql<boolean>`expires_at > clock_timestamp()`.as('active'))
      .where('user_id', '=', userId)
      .where('key', '=', key)
      .executeTakeFirstOrThrow();
    if (active) {
      if (
        existing.request_hash !== requestHash ||
        existing.response_status !== 202 ||
        existing.response_body === null
      ) {
        throw idempotencyConflict();
      }
      // 同键同请求只复核权限，媒体后来的状态变化不影响原 202 快照。
      return { replayed: true, media: existing.response_body as Media };
    }
  }

  if (media.version !== version) {
    throw versionConflict();
  }

  return { replayed: false, requestHash, media };
}

// 仅在 lockMediaMutation 返回 replayed=false 且同一事务的业务更新成功后调用。
// 只落显式安全字段；不加对象键、数据库行、签名 URL 或凭据。
export async function saveMediaMutationResult(
  transaction: Transaction<Database>,
  userId: string,
  key: string,
  requestHash: string,
  media: Media,
): Promise<Media> {
  const snapshot: Media = {
    notebookId: media.notebookId,
    id: media.id,
    kind: media.kind,
    mimeType: media.mimeType,
    sizeBytes: media.sizeBytes,
    displayName: media.displayName,
    status: media.status,
    version: media.version,
    failureCode: media.failureCode,
    width: media.width,
    height: media.height,
    durationMs: media.durationMs,
    thumbnailUrl: null,
    thumbStatus: media.thumbStatus,
    thumbFailureCode: media.thumbFailureCode,
    createdAt: media.createdAt,
  };
  const record = {
    request_hash: requestHash,
    response_status: 202,
    response_body: sql<unknown>`${JSON.stringify(snapshot)}::jsonb`,
    expires_at: sql<Date>`clock_timestamp() + interval '720 hours'`,
  };

  await transaction
    .insertInto('idempotency_keys')
    .values({ user_id: userId, key, ...record })
    .onConflict((conflict) =>
      conflict.columns(['user_id', 'key']).doUpdateSet(record),
    )
    .execute();

  return snapshot;
}

function fingerprint(
  action: MediaMutationAction,
  mediaId: string,
  version: number,
): string {
  const key = hkdfSync(
    'sha256',
    readBase64Key('ACCESS_TOKEN_KEY_BASE64', 32),
    Buffer.alloc(0),
    FINGERPRINT_DOMAIN,
    32,
  );
  return createHmac('sha256', Buffer.from(key))
    .update(JSON.stringify([action, mediaId.toLowerCase(), version]))
    .digest('base64url');
}
