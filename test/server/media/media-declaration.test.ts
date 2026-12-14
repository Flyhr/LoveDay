import { describe, expect, it } from 'vitest';
import {
  validateMediaDeclaration,
  verifyMediaObject,
} from '../../../server/src/media/media-declaration';

const IMAGE_MAX = 20_971_520;
const AUDIO_MAX = 52_428_800;
const VIDEO_MAX = 209_715_200;
const FILE_MAX = 20_971_520;

type Declaration = Parameters<typeof validateMediaDeclaration>[0];

function declaration(input: Record<string, unknown>): Declaration {
  return input as unknown as Declaration;
}

function expectCode(operation: () => unknown, code: string): void {
  expect(operation).toThrowError(expect.objectContaining({ code }));
}

describe('validateMediaDeclaration size boundaries', () => {
  it('accepts the exact per-kind maximum and rejects one byte more', () => {
    const cases: Array<['IMAGE' | 'AUDIO' | 'VIDEO' | 'FILE', number, string]> = [
      ['IMAGE', IMAGE_MAX, 'image/png'],
      ['AUDIO', AUDIO_MAX, 'audio/mpeg'],
      ['VIDEO', VIDEO_MAX, 'video/mp4'],
      ['FILE', FILE_MAX, 'application/pdf'],
    ];

    for (const [kind, maximum, mimeType] of cases) {
      const base = {
        kind,
        mimeType,
        sizeBytes: maximum,
        ...(kind === 'FILE' ? { displayName: 'a.pdf' } : {}),
      };
      expect(() => validateMediaDeclaration(declaration(base))).not.toThrow();
      expectCode(
        () =>
          validateMediaDeclaration(
            declaration({ ...base, sizeBytes: maximum + 1 }),
          ),
        'FILE_TOO_LARGE',
      );
    }
  });
});

describe('validateMediaDeclaration MIME and extension rules', () => {
  it('accepts the allowlisted media MIME types', () => {
    const images = [
      'image/jpeg',
      'image/png',
      'image/webp',
      'image/heic',
      'image/heif',
    ];
    const audio = [
      'audio/mp4',
      'audio/aac',
      'audio/mpeg',
      'audio/wav',
      'audio/ogg',
    ];
    const video = ['video/mp4', 'video/quicktime', 'video/webm'];

    for (const mimeType of images) {
      expect(() =>
        validateMediaDeclaration(
          declaration({ kind: 'IMAGE', mimeType, sizeBytes: 1 }),
        ),
      ).not.toThrow();
    }
    for (const mimeType of audio) {
      expect(() =>
        validateMediaDeclaration(
          declaration({ kind: 'AUDIO', mimeType, sizeBytes: 1 }),
        ),
      ).not.toThrow();
    }
    for (const mimeType of video) {
      expect(() =>
        validateMediaDeclaration(
          declaration({ kind: 'VIDEO', mimeType, sizeBytes: 1 }),
        ),
      ).not.toThrow();
    }
  });

  it('rejects non-allowlisted media MIME types', () => {
    for (const input of [
      { kind: 'IMAGE', mimeType: 'image/gif' },
      { kind: 'AUDIO', mimeType: 'audio/flac' },
      { kind: 'VIDEO', mimeType: 'video/avi' },
    ]) {
      expectCode(
        () =>
          validateMediaDeclaration(
            declaration({ ...input, sizeBytes: 1 }),
          ),
        'UNSUPPORTED_MEDIA_TYPE',
      );
    }
  });

  it('matches FILE extensions to their canonical MIME type', () => {
    const pairs: Array<[string, string]> = [
      ['a.pdf', 'application/pdf'],
      [
        'a.docx',
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      ],
      [
        'a.xlsx',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      ],
      [
        'a.pptx',
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      ],
      ['a.txt', 'text/plain'],
      ['a.csv', 'text/csv'],
    ];

    for (const [displayName, mimeType] of pairs) {
      expect(() =>
        validateMediaDeclaration(
          declaration({
            kind: 'FILE',
            displayName,
            mimeType,
            sizeBytes: 1,
          }),
        ),
      ).not.toThrow();
    }

    expectCode(
      () =>
        validateMediaDeclaration(
          declaration({
            kind: 'FILE',
            displayName: 'a.pdf',
            mimeType: 'text/plain',
            sizeBytes: 1,
          }),
        ),
      'UNSUPPORTED_MEDIA_TYPE',
    );
    expectCode(
      () =>
        validateMediaDeclaration(
          declaration({
            kind: 'FILE',
            displayName: 'a',
            mimeType: 'application/pdf',
            sizeBytes: 1,
          }),
        ),
      'UNSUPPORTED_MEDIA_TYPE',
    );
  });

  it('accepts uppercase FILE extensions', () => {
    expect(() =>
      validateMediaDeclaration(
        declaration({
          kind: 'FILE',
          displayName: 'REPORT.PDF',
          mimeType: 'application/pdf',
          sizeBytes: 1,
        }),
      ),
    ).not.toThrow();
  });
});

describe('verifyMediaObject', () => {
  const checksum = Buffer.from('abc');
  const base = {
    kind: 'IMAGE' as const,
    size_bytes: '3',
    mime_type: 'image/png',
    checksum_sha256: checksum,
  };
  const head = {
    found: true as const,
    sizeBytes: 3,
    mimeType: 'image/png; charset=binary',
    checksumSha256: checksum.toString('base64'),
  };

  it('accepts a matching object and canonicalizes MIME parameters', () => {
    expect(() => verifyMediaObject(base, head)).not.toThrow();
  });

  it('rejects a missing object or a size mismatch', () => {
    expectCode(
      () => verifyMediaObject(base, { found: false }),
      'MEDIA_STATE_CONFLICT',
    );
    expectCode(
      () => verifyMediaObject(base, { ...head, sizeBytes: 4 }),
      'MEDIA_STATE_CONFLICT',
    );
  });

  it('rejects a MIME or checksum mismatch', () => {
    expectCode(
      () => verifyMediaObject(base, { ...head, mimeType: 'image/jpeg' }),
      'MEDIA_STATE_CONFLICT',
    );
    expectCode(
      () =>
        verifyMediaObject(base, {
          ...head,
          checksumSha256: Buffer.from('other').toString('base64'),
        }),
      'MEDIA_STATE_CONFLICT',
    );
  });
});
