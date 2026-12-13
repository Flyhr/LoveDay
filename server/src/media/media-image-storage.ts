import { createHash } from 'node:crypto';
import { AwsClient } from 'aws4fetch';
import { z } from 'zod';
import { serviceUnavailable } from '../common/api-error';
import type { MediaTable } from '../database/schema';
import {
  imageObjectKey,
  imageThumbnailObjectKey,
} from './media-download-signer';
import {
  pathStyleObjectUrl,
  s3BucketSchema,
  s3RegionSchema,
} from './media-storage-config';
import { quarantineObjectKey } from './media-upload-signer';

const READ_TIMEOUT_MS = 10_000;
const PUT_TIMEOUT_MS = 10_000;

const processingConfig = z.object({
  S3_PROCESSING_ACCESS_KEY: z.string().regex(/^(?!REPLACE_WITH)[\w.-]+$/i),
  S3_PROCESSING_SECRET_KEY: z.string().regex(/^(?!REPLACE_WITH)[!-~]+$/i),
  S3_REGION: s3RegionSchema,
  S3_BUCKET: s3BucketSchema,
});

type ProcessingStorageConfig = z.infer<typeof processingConfig>;

const THUMBNAIL_MIME_TYPE = 'image/webp';

export type ProcessedImageMimeType = 'image/jpeg' | 'image/png' | 'image/webp';

export type MediaImageWriteTarget = Pick<MediaTable, 'id' | 'notebook_id'>;

export type MediaImageReadSource = Pick<
  MediaTable,
  'id' | 'notebook_id' | 'size_bytes' | 'mime_type' | 'checksum_sha256'
>;

export type MediaImageReadTask = 'VALIDATE_MEDIA' | 'THUMBNAIL_MEDIA';

export type MediaImageReadResult =
  | { outcome: 'READ'; bytes: Buffer; mimeType: string }
  | { outcome: 'CONTENT_MISMATCH' };

const HEIC_HEIF_MIME_TYPES = new Set(['image/heic', 'image/heif']);
const HEIC_HEIF_PROCESSED_MIME_TYPES = new Set(['image/jpeg', 'image/png']);

// 只读取隔离区中的原始图片。校验任务严格按数据库声明的格式核对；缩略图
// 任务在 READY 后看到的 mime_type 已是正式格式，因此除同格式外只允许
// HEIC/HEIF 原件对应 JPEG/PNG 正式图的转换组合。两种任务都按原始字节数
// 有界读取，并按实际读到的字节重算 SHA-256。签名 GET 不跟随重定向、不
// 重试，并在同一超时内完成响应头与受限读流；存储异常统一转为 503，内容
// 不符返回结构化结果。成功结果的 mimeType 是规范化的响应 MIME，供调用方
// 与实际字节头复核。
export async function readQuarantineImage(
  task: MediaImageReadTask,
  source: MediaImageReadSource,
): Promise<MediaImageReadResult> {
  const config = processingStorageConfig();

  const expectedBytes = Number(source.size_bytes);
  const expectedMimeType = canonicalMimeType(source.mime_type);

  let response: Response;
  try {
    const client = processingStorageClient(config);
    const url = pathStyleObjectUrl(
      config.S3_BUCKET,
      quarantineObjectKey(source.notebook_id, source.id),
    );
    response = await client.fetch(url.href, {
      method: 'GET',
      redirect: 'manual',
      signal: AbortSignal.timeout(READ_TIMEOUT_MS),
    });
  } catch {
    throw serviceUnavailable();
  }

  const body = response.body;
  if (response.status !== 200 || body === null) {
    await cancelBody(body);
    throw serviceUnavailable();
  }

  const responseMimeType = canonicalMimeType(
    response.headers.get('content-type') ?? '',
  );
  if (responseMimeType === '') {
    await cancelBody(body);
    throw serviceUnavailable();
  }
  if (!quarantineMimeTypeAllowed(task, responseMimeType, expectedMimeType)) {
    await cancelBody(body);
    return { outcome: 'CONTENT_MISMATCH' };
  }

  const reader = body.getReader();
  const chunks: Uint8Array[] = [];
  let totalBytes = 0;
  try {
    while (true) {
      const chunk = await reader.read();
      if (chunk.done) {
        break;
      }
      totalBytes += chunk.value.byteLength;
      if (totalBytes > expectedBytes) {
        await reader.cancel().catch(() => undefined);
        return { outcome: 'CONTENT_MISMATCH' };
      }
      chunks.push(chunk.value);
    }
  } catch {
    await reader.cancel().catch(() => undefined);
    throw serviceUnavailable();
  }

  if (totalBytes !== expectedBytes) {
    return { outcome: 'CONTENT_MISMATCH' };
  }

  const bytes = Buffer.concat(chunks, totalBytes);
  // 摘要以实际读到的字节重算，不使用 ETag 或响应头中的声明值。
  const actualSha256 = createHash('sha256').update(bytes).digest();
  if (!actualSha256.equals(source.checksum_sha256)) {
    return { outcome: 'CONTENT_MISMATCH' };
  }

  return { outcome: 'READ', bytes, mimeType: responseMimeType };
}

// 正式图片只接受处理后的最终字节和三种输出格式。对象键固定由日记本与
// 媒体 UUID 生成，重复执行覆盖同一对象；桶保持私有，不发送 ACL 头。
export async function putProcessedImage(
  target: MediaImageWriteTarget,
  mimeType: ProcessedImageMimeType,
  bytes: Buffer,
): Promise<string> {
  return putProcessingObject(
    imageObjectKey(target.notebook_id, target.id),
    mimeType,
    bytes,
  );
}

// 缩略图固定为 WebP，调用方不能指定 MIME 或对象键。
export async function putProcessedImageThumbnail(
  target: MediaImageWriteTarget,
  bytes: Buffer,
): Promise<string> {
  return putProcessingObject(
    imageThumbnailObjectKey(target.notebook_id, target.id),
    THUMBNAIL_MIME_TYPE,
    bytes,
  );
}

async function putProcessingObject(
  objectKey: string,
  mimeType: ProcessedImageMimeType,
  bytes: Buffer,
): Promise<string> {
  const config = processingStorageConfig();
  const checksumSha256 = createHash('sha256').update(bytes).digest('base64');
  const url = pathStyleObjectUrl(config.S3_BUCKET, objectKey);

  let response: Response;
  try {
    response = await processingStorageClient(config).fetch(url.href, {
      method: 'PUT',
      headers: {
        'Content-Type': mimeType,
        'Content-Length': String(bytes.byteLength),
        'x-amz-checksum-sha256': checksumSha256,
      },
      // Buffer 运行时就是 Uint8Array；按 fetch 的字节体类型传入，避免复制图片。
      body: bytes as Uint8Array<ArrayBuffer>,
      redirect: 'manual',
      signal: AbortSignal.timeout(PUT_TIMEOUT_MS),
    });
  } catch {
    throw serviceUnavailable();
  }

  await cancelBody(response.body);
  if (response.status !== 200) {
    throw serviceUnavailable();
  }
  return objectKey;
}

async function cancelBody(
  body: ReadableStream<Uint8Array> | null,
): Promise<void> {
  if (body !== null) {
    await body.cancel().catch(() => undefined);
  }
}

// JPEG、PNG、WebP 的正式图片保持原格式，READY 后的数据库 MIME 仍等于原件
// MIME；HEIC/HEIF 只会在正式图中转成 JPEG 或 PNG，隔离区原件仍是原格式。
function quarantineMimeTypeAllowed(
  task: MediaImageReadTask,
  responseMimeType: string,
  expectedMimeType: string,
): boolean {
  if (responseMimeType === expectedMimeType) {
    return true;
  }
  return (
    task === 'THUMBNAIL_MEDIA' &&
    HEIC_HEIF_MIME_TYPES.has(responseMimeType) &&
    HEIC_HEIF_PROCESSED_MIME_TYPES.has(expectedMimeType)
  );
}

function canonicalMimeType(value: string): string {
  return value.split(';', 1)[0].trim().toLowerCase();
}

function processingStorageConfig(): ProcessingStorageConfig {
  const config = processingConfig.safeParse(process.env);
  if (!config.success) {
    throw serviceUnavailable();
  }
  return config.data;
}

function processingStorageClient(
  config: ProcessingStorageConfig,
): AwsClient {
  return new AwsClient({
    accessKeyId: config.S3_PROCESSING_ACCESS_KEY,
    secretAccessKey: config.S3_PROCESSING_SECRET_KEY,
    service: 's3',
    region: config.S3_REGION,
    retries: 0,
  });
}
