import { createHash } from 'node:crypto';
import { AwsClient } from 'aws4fetch';
import { z } from 'zod';
import { serviceUnavailable } from '../common/api-error';
import type { MediaTable } from '../database/schema';
import {
  pathStyleObjectUrl,
  s3BucketSchema,
  s3RegionSchema,
} from './media-storage-config';
import { quarantineObjectKey } from './media-upload-signer';

const READ_TIMEOUT_MS = 10_000;

const readConfig = z.object({
  S3_PROCESSING_ACCESS_KEY: z.string().regex(/^(?!REPLACE_WITH)[\w.-]+$/i),
  S3_PROCESSING_SECRET_KEY: z.string().regex(/^(?!REPLACE_WITH)[!-~]+$/i),
  S3_REGION: s3RegionSchema,
  S3_BUCKET: s3BucketSchema,
});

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
  const config = readConfig.safeParse(process.env);
  if (!config.success) {
    throw serviceUnavailable();
  }

  const expectedBytes = Number(source.size_bytes);
  const expectedMimeType = canonicalMimeType(source.mime_type);

  let response: Response;
  try {
    const client = new AwsClient({
      accessKeyId: config.data.S3_PROCESSING_ACCESS_KEY,
      secretAccessKey: config.data.S3_PROCESSING_SECRET_KEY,
      service: 's3',
      region: config.data.S3_REGION,
      retries: 0,
    });
    const url = pathStyleObjectUrl(
      config.data.S3_BUCKET,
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
