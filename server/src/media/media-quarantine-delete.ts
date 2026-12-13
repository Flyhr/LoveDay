import { AwsClient } from 'aws4fetch';
import { z } from 'zod';
import { serviceUnavailable } from '../common/api-error';
import {
  pathStyleObjectUrl,
  s3BucketSchema,
  s3RegionSchema,
} from './media-storage-config';
import { quarantineObjectKey } from './media-upload-signer';

const DELETE_TIMEOUT_MS = 2_000;

const deleteConfig = z.object({
  S3_CLEANUP_ACCESS_KEY: z.string().regex(/^(?!REPLACE_WITH)[\w.-]+$/i),
  S3_CLEANUP_SECRET_KEY: z.string().regex(/^(?!REPLACE_WITH)[!-~]+$/i),
  S3_REGION: s3RegionSchema,
  S3_BUCKET: s3BucketSchema,
});

export async function deleteQuarantineObject(
  notebookId: string,
  mediaId: string,
): Promise<void> {
  const config = deleteConfig.safeParse(process.env);
  if (!config.success) {
    throw serviceUnavailable();
  }

  const client = new AwsClient({
    accessKeyId: config.data.S3_CLEANUP_ACCESS_KEY,
    secretAccessKey: config.data.S3_CLEANUP_SECRET_KEY,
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
      method: 'DELETE',
      redirect: 'manual',
      signal: AbortSignal.timeout(DELETE_TIMEOUT_MS),
    });
  } catch {
    throw serviceUnavailable();
  }

  if (response.status !== 204) {
    throw serviceUnavailable();
  }
}
