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

export type MediaImageReadResult =
  | { outcome: 'READ'; bytes: Buffer }
  | { outcome: 'CONTENT_MISMATCH' };

// 只读取隔离区中的原始图片。签名 GET 不跟随重定向、不重试，并在同一超时内
// 完成响应头与受限读流；存储异常统一转为 503，内容不符返回结构化结果。
export async function readQuarantineImage(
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
  if (responseMimeType !== expectedMimeType) {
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

  return { outcome: 'READ', bytes };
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
