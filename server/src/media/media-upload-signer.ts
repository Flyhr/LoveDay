import { AwsV4Signer } from 'aws4fetch';
import { z } from 'zod';
import { mediaStateConflict, serviceUnavailable } from '../common/api-error';
import type { MediaInitDto } from './media.dto';
import {
  pathStyleObjectUrl,
  s3BucketSchema,
  s3RegionSchema,
} from './media-storage-config';

type UploadReservation = Pick<
  MediaInitDto,
  'notebookId' | 'mimeType' | 'sizeBytes' | 'checksumSha256'
> & {
  mediaId: string;
  reservedUntil: Date;
};

export function quarantineObjectKey(notebookId: string, mediaId: string): string {
  return `quarantine/${notebookId.toLowerCase()}/${mediaId.toLowerCase()}`;
}

const uploadConfig = z.object({
  S3_UPLOAD_ACCESS_KEY: z.string().regex(/^(?!REPLACE_WITH)[\w.-]+$/i),
  S3_UPLOAD_SECRET_KEY: z.string().regex(/^(?!REPLACE_WITH)[!-~]+$/i),
  S3_REGION: s3RegionSchema,
  S3_BUCKET: s3BucketSchema,
});

export async function signMediaUpload(reservation: UploadReservation, now: Date) {
  const { notebookId, mediaId, mimeType, sizeBytes, checksumSha256 } = reservation;
  const remainingMs = reservation.reservedUntil.getTime() - now.getTime();
  const expiresIn = Math.min(900, Math.floor(remainingMs / 1000));
  if (!Number.isInteger(expiresIn) || expiresIn < 1) {
    throw mediaStateConflict();
  }

  const config = uploadConfig.safeParse(process.env);
  if (!config.success) {
    throw serviceUnavailable();
  }
  const url = pathStyleObjectUrl(
    config.data.S3_BUCKET,
    quarantineObjectKey(notebookId, mediaId),
  );
  url.searchParams.set('X-Amz-Expires', String(expiresIn));
  const headers = {
    'Content-Type': mimeType,
    'Content-Length': String(sizeBytes),
    'x-amz-checksum-sha256': checksumSha256,
  };

  try {
    const signer = new AwsV4Signer({
      method: 'PUT',
      url: url.href,
      headers,
      accessKeyId: config.data.S3_UPLOAD_ACCESS_KEY,
      secretAccessKey: config.data.S3_UPLOAD_SECRET_KEY,
      service: 's3',
      region: config.data.S3_REGION,
      datetime: now.toISOString().replace(/[:-]|\.\d{3}/g, ''),
      signQuery: true,
      allHeaders: true,
    });
    const signed = await signer.sign();
    return { uploadUrl: signed.url.href, headers, expiresIn };
  } catch {
    throw serviceUnavailable();
  }
}
