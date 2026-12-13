import { AwsV4Signer } from 'aws4fetch';
import { z } from 'zod';
import { serviceUnavailable } from '../common/api-error';
import {
  pathStyleObjectUrl,
  s3BucketSchema,
  s3RegionSchema,
} from './media-storage-config';

const DOWNLOAD_URL_TTL_SECONDS = 300;

const downloadConfig = z.object({
  S3_DOWNLOAD_ACCESS_KEY: z.string().regex(/^(?!REPLACE_WITH)[\w.-]+$/i),
  S3_DOWNLOAD_SECRET_KEY: z.string().regex(/^(?!REPLACE_WITH)[!-~]+$/i),
  S3_REGION: s3RegionSchema,
  S3_BUCKET: s3BucketSchema,
});

export type MediaDownloadKind = 'original' | 'thumbnail';

export type MediaDownloadTarget = {
  notebookId: string;
  mediaId: string;
  kind: MediaDownloadKind;
};

export function imageObjectKey(notebookId: string, mediaId: string): string {
  return `images/${notebookId.toLowerCase()}/${mediaId.toLowerCase()}`;
}

export function imageThumbnailObjectKey(
  notebookId: string,
  mediaId: string,
): string {
  return `thumbnails/${notebookId.toLowerCase()}/${mediaId.toLowerCase()}`;
}

export async function signMediaDownload(
  target: MediaDownloadTarget,
  now: Date,
): Promise<{ downloadUrl: string; expiresIn: number }> {
  const config = downloadConfig.safeParse(process.env);
  if (!config.success) {
    throw serviceUnavailable();
  }

  const { notebookId, mediaId, kind } = target;
  const key =
    kind === 'thumbnail'
      ? imageThumbnailObjectKey(notebookId, mediaId)
      : imageObjectKey(notebookId, mediaId);

  try {
    const url = pathStyleObjectUrl(config.data.S3_BUCKET, key);
    url.searchParams.set('X-Amz-Expires', String(DOWNLOAD_URL_TTL_SECONDS));

    const signer = new AwsV4Signer({
      method: 'GET',
      url: url.href,
      accessKeyId: config.data.S3_DOWNLOAD_ACCESS_KEY,
      secretAccessKey: config.data.S3_DOWNLOAD_SECRET_KEY,
      service: 's3',
      region: config.data.S3_REGION,
      datetime: now.toISOString().replace(/[:-]|\.\d{3}/g, ''),
      signQuery: true,
    });
    const signed = await signer.sign();
    return {
      downloadUrl: signed.url.href,
      expiresIn: DOWNLOAD_URL_TTL_SECONDS,
    };
  } catch {
    throw serviceUnavailable();
  }
}
