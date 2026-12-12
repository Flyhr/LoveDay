import { AwsClient } from 'aws4fetch';
import { z } from 'zod';
import { serviceUnavailable } from '../common/api-error';
import {
  pathStyleObjectUrl,
  s3BucketSchema,
  s3RegionSchema,
} from './media-storage-config';
import { quarantineObjectKey } from './media-upload-signer';

const HEAD_TIMEOUT_MS = 2_000;
const SHA256_BASE64 = /^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=$/;

const headConfig = z.object({
  S3_ACCESS_KEY: z.string().regex(/^(?!REPLACE_WITH)[\w.-]+$/i),
  S3_SECRET_KEY: z.string().regex(/^(?!REPLACE_WITH)[!-~]+$/i),
  S3_REGION: s3RegionSchema,
  S3_BUCKET: s3BucketSchema,
});

export type QuarantineObjectHeadResult =
  | { found: false }
  | {
      found: true;
      sizeBytes: number;
      mimeType: string;
      checksumSha256: string;
    };

export async function headQuarantineObject(
  notebookId: string,
  mediaId: string,
): Promise<QuarantineObjectHeadResult> {
  const config = headConfig.safeParse(process.env);
  if (!config.success) {
    throw serviceUnavailable();
  }

  const client = new AwsClient({
    accessKeyId: config.data.S3_ACCESS_KEY,
    secretAccessKey: config.data.S3_SECRET_KEY,
    service: 's3',
    region: config.data.S3_REGION,
    retries: 0,
  });
  const url = pathStyleObjectUrl(
    config.data.S3_BUCKET,
    quarantineObjectKey(notebookId, mediaId),
  );

  let response: Response;
  try {
    response = await client.fetch(url.href, {
      method: 'HEAD',
      headers: { 'x-amz-checksum-mode': 'ENABLED' },
      redirect: 'manual',
      signal: AbortSignal.timeout(HEAD_TIMEOUT_MS),
    });
  } catch {
    throw serviceUnavailable();
  }

  if (response.status === 404) {
    return { found: false };
  }
  if (response.status !== 200) {
    throw serviceUnavailable();
  }

  const sizeBytes = parseContentLength(response.headers.get('content-length'));
  const mimeType = response.headers.get('content-type')?.trim() ?? '';
  const checksumSha256 = parseChecksumSha256(
    response.headers.get('x-amz-checksum-sha256'),
  );
  if (sizeBytes === null || mimeType === '' || checksumSha256 === null) {
    throw serviceUnavailable();
  }

  return { found: true, sizeBytes, mimeType, checksumSha256 };
}

function parseContentLength(value: string | null): number | null {
  if (value === null || !/^\d+$/.test(value)) {
    return null;
  }
  const sizeBytes = Number(value);
  return Number.isSafeInteger(sizeBytes) ? sizeBytes : null;
}

function parseChecksumSha256(value: string | null): string | null {
  if (value === null || !SHA256_BASE64.test(value)) {
    return null;
  }
  return Buffer.from(value, 'base64').length === 32 ? value : null;
}
