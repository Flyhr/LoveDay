import { AwsV4Signer } from 'aws4fetch';
import { z } from 'zod';
import { mediaStateConflict, serviceUnavailable } from '../common/api-error';
import type { MediaInitDto } from './media.dto';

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
  S3_REGION: z.string().regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/).default('us-east-1'),
  S3_BUCKET: z.string()
    .regex(/^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$/)
    .refine((name) => !name.includes('..') && !z.regexes.ipv4.test(name)),
});

function uploadEndpoint(): URL {
  let endpoint = process.env.S3_ENDPOINT;
  if (endpoint === undefined) {
    const port = process.env.S3_PORT ?? '8333';
    if (!/^\d{1,5}$/.test(port)) {
      throw serviceUnavailable();
    }
    endpoint = `http://127.0.0.1:${port}`;
  }

  const url = URL.parse(endpoint);
  if (
    !url ||
    !/^https?:\/\/[^/]/i.test(endpoint) ||
    /[\s\\@?#]/.test(endpoint) ||
    url.port === '0'
  ) {
    throw serviceUnavailable();
  }
  return url;
}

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
  const url = uploadEndpoint();
  const key = quarantineObjectKey(notebookId, mediaId);
  url.pathname = `${url.pathname.replace(/\/+$/, '')}/${config.data.S3_BUCKET}/${key}`;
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
