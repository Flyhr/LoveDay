import { fileTooLarge, unsupportedMediaType } from '../common/api-error';
import type { MediaInitDto } from './media.dto';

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
