import { describe, expect, it } from 'vitest';
import { inspectImageHeader } from '../../../server/src/media/media-image-header';
import {
  buildHeif,
  buildPng,
  buildWebp,
} from '../support/media-fixtures';

const jpeg = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x00]);

describe('inspectImageHeader declared MIME dispatch', () => {
  it('normalizes case and parameters', () => {
    expect(inspectImageHeader(jpeg, 'IMAGE/JPEG; charset=binary')).toEqual({
      outcome: 'SUPPORTED',
      encoder: 'JPEG',
    });
    expect(inspectImageHeader(buildPng({ width: 1, height: 1 }), 'image/png'))
      .toEqual({ outcome: 'SUPPORTED', encoder: 'PNG' });
  });

  it('rejects unsupported declared MIME types', () => {
    expect(inspectImageHeader(jpeg, 'image/gif')).toEqual({
      outcome: 'REJECTED',
      reason: 'UNSUPPORTED_DECLARED_MIME',
    });
  });

  it('rejects content that does not match the declared MIME', () => {
    expect(inspectImageHeader(jpeg, 'image/png')).toEqual({
      outcome: 'REJECTED',
      reason: 'CONTENT_MISMATCH',
    });
  });
});

describe('JPEG header inspection', () => {
  it('accepts the SOI marker and rejects a wrong signature', () => {
    expect(inspectImageHeader(jpeg, 'image/jpeg').outcome).toBe('SUPPORTED');
    expect(
      inspectImageHeader(Buffer.from([0xff, 0xd8, 0x00]), 'image/jpeg'),
    ).toEqual({ outcome: 'REJECTED', reason: 'CONTENT_MISMATCH' });
  });
});

describe('PNG header inspection', () => {
  it('accepts a still PNG with IHDR before IDAT', () => {
    expect(
      inspectImageHeader(buildPng({ width: 2, height: 3 }), 'image/png'),
    ).toEqual({ outcome: 'SUPPORTED', encoder: 'PNG' });
  });

  it('rejects APNG animation chunks before IDAT', () => {
    expect(
      inspectImageHeader(
        buildPng({ width: 2, height: 3, animated: true }),
        'image/png',
      ),
    ).toEqual({ outcome: 'REJECTED', reason: 'ANIMATED' });
  });

  it('rejects a PNG whose first chunk is not IHDR', () => {
    const malformed = Buffer.concat([
      Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
      Buffer.from([0, 0, 0, 0, 0x49, 0x44, 0x41, 0x54, 0, 0, 0, 0]),
    ]);
    expect(inspectImageHeader(malformed, 'image/png')).toEqual({
      outcome: 'REJECTED',
      reason: 'MALFORMED_HEADER',
    });
  });

  it('rejects a truncated signature and a PNG without image data', () => {
    expect(
      inspectImageHeader(Buffer.from([0x89, 0x50, 0x4e, 0x47]), 'image/png'),
    ).toEqual({ outcome: 'REJECTED', reason: 'CONTENT_MISMATCH' });
    expect(
      inspectImageHeader(
        Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
        'image/png',
      ),
    ).toEqual({ outcome: 'REJECTED', reason: 'MALFORMED_HEADER' });
    expect(
      inspectImageHeader(
        buildPng({ width: 1, height: 1, includeData: false }),
        'image/png',
      ),
    ).toEqual({ outcome: 'REJECTED', reason: 'MALFORMED_HEADER' });
  });
});

describe('WebP header inspection', () => {
  it('accepts a still WebP with VP8 image data', () => {
    expect(
      inspectImageHeader(
        buildWebp([{ type: 'VP8 ', data: Buffer.alloc(4) }]),
        'image/webp',
      ),
    ).toEqual({ outcome: 'SUPPORTED', encoder: 'WEBP' });
  });

  it('rejects an animated VP8X canvas', () => {
    const vp8x = Buffer.alloc(10);
    vp8x[0] = 0x02;
    expect(
      inspectImageHeader(
        buildWebp([{ type: 'VP8X', data: vp8x }]),
        'image/webp',
      ),
    ).toEqual({ outcome: 'REJECTED', reason: 'ANIMATED' });
  });

  it('rejects ANIM and ANMF chunks', () => {
    for (const type of ['ANIM', 'ANMF']) {
      expect(
        inspectImageHeader(
          buildWebp([{ type, data: Buffer.alloc(4) }]),
          'image/webp',
        ),
      ).toEqual({ outcome: 'REJECTED', reason: 'ANIMATED' });
    }
  });

  it('rejects a wrong RIFF signature and a bad RIFF size', () => {
    expect(
      inspectImageHeader(Buffer.from('RIFXxxxxWEBP'), 'image/webp'),
    ).toEqual({ outcome: 'REJECTED', reason: 'CONTENT_MISMATCH' });
    expect(
      inspectImageHeader(Buffer.from('RIFFxxxxWEBP'), 'image/webp'),
    ).toEqual({ outcome: 'REJECTED', reason: 'MALFORMED_HEADER' });
    expect(
      inspectImageHeader(
        buildWebp([{ type: 'VP8 ', data: Buffer.alloc(4) }], {
          riffSizeOverride: 100,
        }),
        'image/webp',
      ),
    ).toEqual({ outcome: 'REJECTED', reason: 'MALFORMED_HEADER' });
  });
});

describe('HEIF/HEIC header inspection', () => {
  it('accepts still HEIF brands', () => {
    for (const brand of ['mif1', 'mif2', 'heic', 'heix']) {
      expect(inspectImageHeader(buildHeif(brand), 'image/heic')).toEqual({
        outcome: 'SUPPORTED',
        encoder: 'HEIC',
      });
    }
  });

  it('rejects AVIF in the major brand or compatible brands', () => {
    expect(inspectImageHeader(buildHeif('avif'), 'image/heic')).toEqual({
      outcome: 'REJECTED',
      reason: 'AVIF',
    });
    expect(
      inspectImageHeader(buildHeif('heic', ['mif1', 'avis']), 'image/heif'),
    ).toEqual({ outcome: 'REJECTED', reason: 'AVIF' });
  });

  it('rejects image sequence brands', () => {
    expect(inspectImageHeader(buildHeif('msf1'), 'image/heic')).toEqual({
      outcome: 'REJECTED',
      reason: 'SEQUENCE',
    });
  });

  it('rejects unknown brands', () => {
    expect(inspectImageHeader(buildHeif('zzzz'), 'image/heic')).toEqual({
      outcome: 'REJECTED',
      reason: 'UNSUPPORTED_HEIF_BRAND',
    });
  });

  it('rejects a HEIF box without the ftyp header', () => {
    expect(
      inspectImageHeader(Buffer.from('xxxxabcdheic'), 'image/heic'),
    ).toEqual({ outcome: 'REJECTED', reason: 'CONTENT_MISMATCH' });
    expect(
      inspectImageHeader(Buffer.from('xxxxftypheic'), 'image/heic'),
    ).toEqual({ outcome: 'REJECTED', reason: 'MALFORMED_HEADER' });
  });

  it('handles the extended-size ftyp box', () => {
    const box = Buffer.alloc(24);
    box.writeUInt32BE(1, 0);
    box.write('ftyp', 4, 4, 'latin1');
    box.writeBigUInt64BE(24n, 8);
    box.write('heic', 16, 4, 'latin1');
    box.writeUInt32BE(0, 20);
    expect(inspectImageHeader(box, 'image/heic')).toEqual({
      outcome: 'SUPPORTED',
      encoder: 'HEIC',
    });
  });
});
