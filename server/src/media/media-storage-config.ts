import { z } from 'zod';
import { serviceUnavailable } from '../common/api-error';

export const s3RegionSchema = z
  .string()
  .regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/)
  .default('us-east-1');

export const s3BucketSchema = z
  .string()
  .regex(/^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$/)
  .refine((name) => !name.includes('..') && !z.regexes.ipv4.test(name));

function storageEndpoint(): URL {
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

export function pathStyleObjectUrl(bucket: string, key: string): URL {
  const url = storageEndpoint();
  url.pathname = `${url.pathname.replace(/\/+$/, '')}/${bucket}/${key}`;
  return url;
}
