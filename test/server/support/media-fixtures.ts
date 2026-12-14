const PNG_SIGNATURE = Buffer.from([
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
]);

export function pngChunk(type: string, data: Buffer): Buffer {
  const length = Buffer.alloc(4);
  length.writeUInt32BE(data.length);
  return Buffer.concat([
    length,
    Buffer.from(type, 'latin1'),
    data,
    Buffer.alloc(4),
  ]);
}

export interface PngOptions {
  width: number;
  height: number;
  animated?: boolean;
  includeData?: boolean;
}

export function buildPng(options: PngOptions): Buffer {
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(options.width, 0);
  ihdr.writeUInt32BE(options.height, 4);
  ihdr[8] = 8;
  ihdr[9] = 6;

  const chunks: Buffer[] = [PNG_SIGNATURE, pngChunk('IHDR', ihdr)];
  if (options.animated) {
    chunks.push(pngChunk('acTL', Buffer.alloc(8)));
  }
  if (options.includeData !== false) {
    chunks.push(pngChunk('IDAT', Buffer.alloc(0)));
  }
  return Buffer.concat(chunks);
}

export interface WebpChunk {
  type: string;
  data: Buffer;
}

export function buildWebp(
  chunks: WebpChunk[],
  options: { riffSizeOverride?: number } = {},
): Buffer {
  const bodyChunks = chunks.map((chunk) => {
    const header = Buffer.alloc(8);
    header.write(chunk.type, 0, 4, 'latin1');
    header.writeUInt32LE(chunk.data.length, 4);
    const padding = Buffer.alloc(chunk.data.length % 2);
    return Buffer.concat([header, chunk.data, padding]);
  });
  const body = Buffer.concat([Buffer.from('WEBP', 'latin1'), ...bodyChunks]);
  const header = Buffer.alloc(8);
  header.write('RIFF', 0, 4, 'latin1');
  header.writeUInt32LE(options.riffSizeOverride ?? body.length, 4);
  return Buffer.concat([header, body]);
}

export function buildHeif(
  majorBrand: string,
  compatibleBrands: string[] = [],
): Buffer {
  const boxSize = 16 + compatibleBrands.length * 4;
  const header = Buffer.alloc(16);
  header.writeUInt32BE(boxSize, 0);
  header.write('ftyp', 4, 4, 'latin1');
  header.write(majorBrand, 8, 4, 'latin1');
  header.writeUInt32BE(0, 12);
  return Buffer.concat([
    header,
    ...compatibleBrands.map((brand) => Buffer.from(brand, 'latin1')),
  ]);
}
