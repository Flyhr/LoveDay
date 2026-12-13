const PNG_SIGNATURE = Buffer.from([
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
]);

const WEBP_ANIMATION_FLAG = 0x02;
const WEBP_VP8X_PAYLOAD_LENGTH = 10;

// 预接受结构品牌与 HEVC 品牌；结构品牌的具体编码仍由后续实际解码确认。
// 其他编码品牌的 ImageMagick 支持尚未确认，暂不预接受。
const HEIF_STILL_BRANDS = new Set([
  'mif1',
  'mif2',
  'mif3',
  'heic',
  'heix',
  'heim',
  'heis',
]);

const HEIF_SEQUENCE_BRANDS = new Set([
  'msf1',
  'hevc',
  'hevx',
  'hevm',
  'hevs',
  'vvis',
  'avcs',
  'jpgs',
  'evbs',
  'evms',
]);

const AVIF_BRANDS = new Set(['avif', 'avis', 'avio']);

export type MediaImageMagickEncoder = 'JPEG' | 'PNG' | 'WEBP' | 'HEIC';

export type MediaImageHeaderRejection =
  | 'UNSUPPORTED_DECLARED_MIME'
  | 'CONTENT_MISMATCH'
  | 'ANIMATED'
  | 'AVIF'
  | 'SEQUENCE'
  | 'UNSUPPORTED_HEIF_BRAND'
  | 'MALFORMED_HEADER';

export type MediaImageHeaderResult =
  | { outcome: 'SUPPORTED'; encoder: MediaImageMagickEncoder }
  | { outcome: 'REJECTED'; reason: MediaImageHeaderRejection };

// 只核对解码前必须确认的容器签名、声明格式和动画标记，不证明像素可解码。
// 像素上限、实际解码和最终帧数由后续受限处理器核对。
export function inspectImageHeader(
  bytes: Buffer,
  declaredMimeType: string,
): MediaImageHeaderResult {
  switch (canonicalMimeType(declaredMimeType)) {
    case 'image/jpeg':
      return inspectJpeg(bytes);
    case 'image/png':
      return inspectPng(bytes);
    case 'image/webp':
      return inspectWebp(bytes);
    case 'image/heic':
    case 'image/heif':
      // 两种声明共用 ISO BMFF 容器和 ImageMagick 的 HEIC 输入编码器。
      return inspectHeif(bytes);
    default:
      return rejected('UNSUPPORTED_DECLARED_MIME');
  }
}

function inspectJpeg(bytes: Buffer): MediaImageHeaderResult {
  if (
    bytes.length < 3 ||
    bytes[0] !== 0xff ||
    bytes[1] !== 0xd8 ||
    bytes[2] !== 0xff
  ) {
    return rejected('CONTENT_MISMATCH');
  }
  return supported('JPEG');
}

function inspectPng(bytes: Buffer): MediaImageHeaderResult {
  if (bytes.length < 8 || !bytes.subarray(0, 8).equals(PNG_SIGNATURE)) {
    return rejected('CONTENT_MISMATCH');
  }

  let offset = 8;
  let firstChunk = true;
  while (offset + 12 <= bytes.length) {
    const length = bytes.readUInt32BE(offset);
    const type = bytes.toString('latin1', offset + 4, offset + 8);
    const chunkEnd = offset + 12 + length;
    if (chunkEnd > bytes.length) {
      return rejected('MALFORMED_HEADER');
    }

    if (firstChunk) {
      if (type !== 'IHDR' || length !== 13) {
        return rejected('MALFORMED_HEADER');
      }
      firstChunk = false;
    } else if (type === 'acTL' || type === 'fcTL' || type === 'fdAT') {
      return rejected('ANIMATED');
    } else if (type === 'IDAT') {
      // APNG 控制块按规范位于首个 IDAT 之前，读到图像数据即可判定为静态。
      return supported('PNG');
    } else if (type === 'IEND') {
      return rejected('MALFORMED_HEADER');
    }

    offset = chunkEnd;
  }

  return rejected('MALFORMED_HEADER');
}

function inspectWebp(bytes: Buffer): MediaImageHeaderResult {
  if (
    bytes.length < 12 ||
    bytes.toString('latin1', 0, 4) !== 'RIFF' ||
    bytes.toString('latin1', 8, 12) !== 'WEBP'
  ) {
    return rejected('CONTENT_MISMATCH');
  }

  const riffSize = bytes.readUInt32LE(4);
  const riffEnd = riffSize + 8;
  if (riffSize < 4 || riffEnd > bytes.length) {
    return rejected('MALFORMED_HEADER');
  }

  let offset = 12;
  while (offset + 8 <= riffEnd) {
    const type = bytes.toString('latin1', offset, offset + 4);
    const size = bytes.readUInt32LE(offset + 4);
    const payloadStart = offset + 8;
    const payloadEnd = payloadStart + size;
    const chunkEnd = payloadEnd + (size & 1);
    if (payloadEnd > riffEnd || chunkEnd > riffEnd) {
      return rejected('MALFORMED_HEADER');
    }

    if (type === 'VP8X') {
      if (size !== WEBP_VP8X_PAYLOAD_LENGTH) {
        return rejected('MALFORMED_HEADER');
      }
      // VP8X 的动画标志仅为 bit 1；透明标志和 ALPH 辅助块不构成动画。
      if ((bytes[payloadStart] & WEBP_ANIMATION_FLAG) !== 0) {
        return rejected('ANIMATED');
      }
    } else if (type === 'ANIM' || type === 'ANMF') {
      return rejected('ANIMATED');
    } else if (type === 'VP8 ' || type === 'VP8L') {
      // 动画控制块按规范位于图像数据之前，读到首个图像数据块即可判定为静态。
      return supported('WEBP');
    }

    offset = chunkEnd;
  }

  return rejected('MALFORMED_HEADER');
}

function inspectHeif(bytes: Buffer): MediaImageHeaderResult {
  if (bytes.length < 8 || bytes.toString('latin1', 4, 8) !== 'ftyp') {
    return rejected('CONTENT_MISMATCH');
  }

  const size32 = bytes.readUInt32BE(0);
  let boxSize: number;
  let majorBrandOffset: number;
  if (size32 === 1) {
    // 扩展尺寸：类型字段后是 8 字节 largesize，品牌区整体后移 8 字节。
    if (bytes.length < 24) {
      return rejected('MALFORMED_HEADER');
    }
    const largeSize = bytes.readBigUInt64BE(8);
    if (largeSize < 24n || largeSize > BigInt(bytes.length)) {
      return rejected('MALFORMED_HEADER');
    }
    boxSize = Number(largeSize);
    majorBrandOffset = 16;
  } else {
    if (size32 < 16 || size32 > bytes.length) {
      return rejected('MALFORMED_HEADER');
    }
    boxSize = size32;
    majorBrandOffset = 8;
  }

  const compatibleBrandsOffset = majorBrandOffset + 8;
  if ((boxSize - compatibleBrandsOffset) % 4 !== 0) {
    return rejected('MALFORMED_HEADER');
  }

  const majorBrand = bytes.toString(
    'latin1',
    majorBrandOffset,
    majorBrandOffset + 4,
  );
  if (AVIF_BRANDS.has(majorBrand)) {
    return rejected('AVIF');
  }
  for (let offset = compatibleBrandsOffset; offset < boxSize; offset += 4) {
    if (AVIF_BRANDS.has(bytes.toString('latin1', offset, offset + 4))) {
      return rejected('AVIF');
    }
  }

  // 主品牌决定是否为序列；兼容品牌和辅助透明通道不参与多帧判断。
  if (HEIF_SEQUENCE_BRANDS.has(majorBrand)) {
    return rejected('SEQUENCE');
  }
  if (!HEIF_STILL_BRANDS.has(majorBrand)) {
    return rejected('UNSUPPORTED_HEIF_BRAND');
  }
  return supported('HEIC');
}

function canonicalMimeType(value: string): string {
  return value.split(';', 1)[0].trim().toLowerCase();
}

function supported(
  encoder: MediaImageMagickEncoder,
): MediaImageHeaderResult {
  return { outcome: 'SUPPORTED', encoder };
}

function rejected(
  reason: MediaImageHeaderRejection,
): MediaImageHeaderResult {
  return { outcome: 'REJECTED', reason };
}
