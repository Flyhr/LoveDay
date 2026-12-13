import type { Selectable } from 'kysely';
import type { MediaTable } from '../database/schema';
import type { Media } from './media.dto';

export type MediaRow = Pick<
  Selectable<MediaTable>,
  | 'id'
  | 'notebook_id'
  | 'kind'
  | 'mime_type'
  | 'size_bytes'
  | 'display_name'
  | 'status'
  | 'version'
  | 'failure_code'
  | 'width'
  | 'height'
  | 'duration_ms'
  | 'thumb_status'
  | 'thumb_failure_code'
  | 'created_at'
>;

const SAFE_FAILURE_CODE = /^[A-Za-z][A-Za-z0-9_]{0,63}$/;

// 只映射 OpenAPI Media 的 16 个字段。kind/status/size/version 等不变式由
// schema.sql、入口声明校验和类型保证，这里不重复校验；也不展开数据库行，
// 避免上传人、对象键、摘要或缩略图键进入响应。缩略图签名留待 M4-4。
export function toMedia(row: MediaRow): Media {
  return {
    notebookId: row.notebook_id,
    id: row.id,
    kind: row.kind,
    mimeType: row.mime_type,
    sizeBytes: Number(row.size_bytes),
    displayName: row.display_name,
    status: row.status,
    version: row.version,
    failureCode: safeFailureCode(row.failure_code),
    width: row.width,
    height: row.height,
    durationMs: row.duration_ms,
    thumbnailUrl: null,
    thumbStatus: row.thumb_status,
    thumbFailureCode: safeFailureCode(row.thumb_failure_code),
    createdAt: row.created_at.toISOString(),
  };
}

// 失败码为自由文本，只放行短标识符形式；路径、异常文本等不安全值不对外返回。
function safeFailureCode(value: string | null): string | null {
  return value === null || !SAFE_FAILURE_CODE.test(value) ? null : value;
}
