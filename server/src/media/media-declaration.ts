import {
  fileTooLarge,
  mediaStateConflict,
  unsupportedMediaType,
} from '../common/api-error';
import type { MediaTable } from '../database/schema';
import type { MediaInitDto } from './media.dto';
import type { QuarantineObjectHeadResult } from './media-quarantine-head';

const maxBytes = {
  IMAGE: 20_971_520,
  AUDIO: 52_428_800,
  VIDEO: 209_715_200,
  FILE: 20_971_520,
};

const mimeTypes = {
  IMAGE: ['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif'],
  AUDIO: ['audio/mp4', 'audio/aac', 'audio/mpeg', 'audio/wav', 'audio/ogg'],
  VIDEO: ['video/mp4', 'video/quicktime', 'video/webm'],
};

const fileMimeTypes = new Map([
  ['pdf', 'application/pdf'],
  ['docx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'],
  ['xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'],
  ['pptx', 'application/vnd.openxmlformats-officedocument.presentationml.presentation'],
  ['txt', 'text/plain'],
  ['csv', 'text/csv'],
]);

export function validateMediaDeclaration(input: MediaInitDto): void {
  const { kind, sizeBytes, mimeType } = input;
  if (sizeBytes > maxBytes[kind]) {
    throw fileTooLarge();
  }
  if (kind === 'FILE') {
    const name = input.displayName!;
    const extension = name.slice(name.lastIndexOf('.') + 1).toLowerCase();
    if (fileMimeTypes.get(extension) !== mimeType) {
      throw unsupportedMediaType();
    }
  } else if (!mimeTypes[kind].includes(mimeType)) {
    throw unsupportedMediaType();
  }
}

type MediaObjectDeclaration = Pick<
  MediaTable,
  'kind' | 'size_bytes' | 'mime_type' | 'checksum_sha256'
>;

// 调用方须先复核上传人与可写本权限，并在锁定预留后传入其声明字段。
export function verifyMediaObject(
  declaration: MediaObjectDeclaration,
  object: QuarantineObjectHeadResult,
): void {
  if (!object.found) {
    throw mediaStateConflict();
  }
  if (object.sizeBytes > maxBytes[declaration.kind]) {
    throw fileTooLarge();
  }
  if (
    object.sizeBytes !== Number(declaration.size_bytes) ||
    canonicalMimeType(object.mimeType) !==
      canonicalMimeType(declaration.mime_type) ||
    !declaration.checksum_sha256.equals(
      Buffer.from(object.checksumSha256, 'base64'),
    )
  ) {
    throw mediaStateConflict();
  }
}

function canonicalMimeType(value: string): string {
  return value.split(';', 1)[0].trim().toLowerCase();
}
