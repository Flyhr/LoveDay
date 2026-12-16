import {
  inspectImageHeader,
  type MediaImageHeaderRejection,
  type MediaImageMagickEncoder,
} from './media-image-header';
import { runImageProcess } from './media-image-process';
import type { ProcessedImageMimeType } from './media-image-storage';

const MAX_PIXELS = 40_000_000;
const MAX_DIMENSION = 100_000;
// libjpeg-turbo 的 JPEG 编码器把单边限制在 65500 像素。无透明通道的
// HEIC/HEIF 超过该边时改转 PNG 保留完整分辨率；恰好等于 65500 仍可编码。
const JPEG_MAX_DIMENSION = 65_500;
const THUMBNAIL_EDGE = 512;

// 120 秒租约中为读取和写入各预留 10 秒，并为数据库写回预留 10 秒。
// 容器清理最多再占 5 秒，因此探测、解码和输出校验共享 85 秒总预算。
const PROCESSOR_BUDGET_MS = 90_000;
const CONTAINER_CLEANUP_RESERVE_MS = 5_000;
const MIN_STEP_TIMEOUT_MS = 5_000;
const PROBE_TIMEOUT_MS = 10_000;
const ALPHA_PROBE_TIMEOUT_MS = 15_000;
const DECODE_TIMEOUT_MS = 70_000;
const OUTPUT_PROBE_TIMEOUT_MS = 10_000;
const OUTPUT_TRANSPARENCY_PROBE_TIMEOUT_MS = 15_000;

const PROBE_OUTPUT_LIMIT_BYTES = 4 * 1024;
// 宿主会完整缓冲容器 stdout；正式图上限 134217728 字节（128 MiB）恰好允许，
// 只有超过才返回 OUTPUT_TOO_LARGE。缩略图上限高于 512px WebP 的合理体积。
const FULL_OUTPUT_LIMIT_BYTES = 134_217_728;
const THUMBNAIL_OUTPUT_LIMIT_BYTES = 4 * 1024 * 1024;

const IDENTIFY_ARGS = [
  'identify',
  '-ping',
  '-format',
  '%m|%n|%w|%h|%[orientation]|%[channels]',
  '-',
] as const;

// HEIC/HEIF 的透明辅助图像在 -ping 下可能不会进入 alpha 通道。先用上面的
// 有界探测确认格式、帧数和尺寸，再用 +ping 读取真实通道和是否全不透明。
const IDENTIFY_CHANNELS_ARGS = [
  'identify',
  '+ping',
  '-format',
  '%[channels]|%[opaque]',
  '-',
] as const;

const IDENTIFY_OPAQUE_ARGS = [
  'identify',
  '+ping',
  '-format',
  '%[opaque]',
  '-',
] as const;

// 输出探测需要实际像素判断透明是否保留，仅在输入带 alpha 时使用。
const IDENTIFY_TRANSPARENCY_ARGS = [
  'identify',
  '+ping',
  '-format',
  '%m|%n|%w|%h|%[orientation]|%[channels]|%[opaque]',
  '-',
] as const;

const FULL_JPEG_ARGS = [
  '-',
  '-auto-orient',
  '-strip',
  '-quality',
  '92',
  'jpeg:-',
] as const;

const FULL_PNG_ARGS = ['-', '-auto-orient', '-strip', 'png:-'] as const;

const FULL_WEBP_ARGS = ['-', '-auto-orient', '-strip', 'webp:-'] as const;

const THUMBNAIL_ARGS = [
  '-',
  '-auto-orient',
  '-strip',
  '-thumbnail',
  '512x512>',
  '-quality',
  '85',
  'webp:-',
] as const;

const MIME_BY_FORMAT = {
  JPEG: 'image/jpeg',
  PNG: 'image/png',
  WEBP: 'image/webp',
} as const satisfies Record<'JPEG' | 'PNG' | 'WEBP', ProcessedImageMimeType>;

export type MediaImageCodecTarget = 'FULL' | 'THUMBNAIL';

// 失败原因只使用固定安全标识，可直接作为 jobs.last_error_code；异常文本、
// stderr、路径或用户输入不会进入返回值。
export type MediaImageCodecRejection =
  | 'UNSUPPORTED_FORMAT'
  | 'CONTENT_MISMATCH'
  | 'ANIMATED'
  | 'MALFORMED_IMAGE'
  | 'PIXEL_LIMIT_EXCEEDED'
  | 'DECODE_FAILED'
  | 'OUTPUT_TOO_LARGE'
  | 'OUTPUT_INVALID';

export type MediaImageCodecRetryReason =
  | 'DEPENDENCY_UNAVAILABLE'
  | 'TIMED_OUT'
  | 'SIGNALED';

export type MediaImageCodecResult =
  | {
      outcome: 'SUCCEEDED';
      mimeType: ProcessedImageMimeType;
      width: number;
      height: number;
      bytes: Buffer;
    }
  | { outcome: 'REJECTED'; reason: MediaImageCodecRejection }
  | { outcome: 'RETRYABLE'; reason: MediaImageCodecRetryReason };

type ProbeFormat = 'JPEG' | 'PNG' | 'WEBP' | 'HEIC';

interface ImageProbe {
  format: ProbeFormat;
  frames: number;
  width: number;
  height: number;
  orientation: number;
  // HEIC/HEIF 的 -ping 通道可能不可靠，允许由完整读取覆盖；其他格式
  // 以及输出探测必须能确认通道，否则按格式错误拒绝。
  hasAlpha: boolean | undefined;
  // 只在需要实际透明核验的完整读取中提供；-ping 不计算像素属性。
  opaque?: boolean;
}

interface ImageTransparency {
  hasAlpha: boolean;
  opaque: boolean;
}

type TransparencyResult =
  | { outcome: 'PROBED'; transparency: ImageTransparency }
  | { outcome: 'REJECTED'; reason: MediaImageCodecRejection }
  | { outcome: 'RETRYABLE'; reason: MediaImageCodecRetryReason };

type OpaqueResult =
  | { outcome: 'PROBED'; opaque: boolean }
  | { outcome: 'REJECTED'; reason: MediaImageCodecRejection }
  | { outcome: 'RETRYABLE'; reason: MediaImageCodecRetryReason };

type ProbeResult =
  | { outcome: 'PROBED'; probe: ImageProbe }
  | { outcome: 'REJECTED'; reason: MediaImageCodecRejection }
  | { outcome: 'RETRYABLE'; reason: MediaImageCodecRetryReason };

// 输入必须是隔离区原件 Buffer 和数据库中的可信 MIME；目标只允许正式图或
// 缩略图。容器参数、输出格式和资源上限全部由本文件固定，调用方不能传入
// ImageMagick 选项、文件名或格式前缀。本函数不保存跨调用状态，不同媒体或
// 目标可以并行处理，容器名由 runImageProcess 按次生成。
export async function processMediaImage(
  input: Buffer,
  sourceMimeType: string,
  target: MediaImageCodecTarget,
): Promise<MediaImageCodecResult> {
  const header = inspectImageHeader(input, sourceMimeType);
  if (header.outcome === 'REJECTED') {
    return rejected(headerRejection(header.reason));
  }

  // inspectImageHeader 已确认 PNG 签名、首块为长度 13 且在缓冲区内完整的
  // IHDR，并已找到 IDAT；直接读取 IHDR 大端宽高（偏移 16/20）在解码前
  // 拒绝单边超限，后续探测仍复核格式、帧数和像素。
  if (
    header.encoder === 'PNG' &&
    (input.readUInt32BE(16) > MAX_DIMENSION ||
      input.readUInt32BE(20) > MAX_DIMENSION)
  ) {
    return rejected('PIXEL_LIMIT_EXCEEDED');
  }

  const deadline =
    Date.now() + PROCESSOR_BUDGET_MS - CONTAINER_CLEANUP_RESERVE_MS;

  const inputProbeTimeout = stepTimeout(deadline, PROBE_TIMEOUT_MS);
  if (inputProbeTimeout === undefined) {
    return retryable('TIMED_OUT');
  }
  const inputProbeResult = await probeImage(
    IDENTIFY_ARGS,
    input,
    inputProbeTimeout,
    'MALFORMED_IMAGE',
  );
  if (inputProbeResult.outcome !== 'PROBED') {
    return inputProbeResult;
  }
  const inputProbe = inputProbeResult.probe;

  if (!formatMatchesEncoder(inputProbe.format, header.encoder)) {
    return rejected('CONTENT_MISMATCH');
  }
  if (inputProbe.frames !== 1) {
    return rejected('ANIMATED');
  }
  // 宽高任一超过 100000 或总像素超过 4000 万都属于像素上限；恰好等于允许。
  if (
    inputProbe.width > MAX_DIMENSION ||
    inputProbe.height > MAX_DIMENSION ||
    inputProbe.width * inputProbe.height > MAX_PIXELS
  ) {
    return rejected('PIXEL_LIMIT_EXCEEDED');
  }

  let inputHasAlpha: boolean;
  let inputOpaque: boolean | undefined;

  if (header.encoder === 'HEIC') {
    // HEIC/HEIF 的 alpha 在 -ping 下可能丢失。尺寸、帧数和像素上限已由
    // 上面的有界探测确认，现在读取真实通道和实际透明性。
    const channelProbeTimeout = stepTimeout(
      deadline,
      ALPHA_PROBE_TIMEOUT_MS,
    );
    if (channelProbeTimeout === undefined) {
      return retryable('TIMED_OUT');
    }
    const channelProbeResult = await probeTransparency(
      input,
      channelProbeTimeout,
      'MALFORMED_IMAGE',
    );
    if (channelProbeResult.outcome !== 'PROBED') {
      return channelProbeResult;
    }
    inputHasAlpha = channelProbeResult.transparency.hasAlpha;
    inputOpaque = channelProbeResult.transparency.opaque;
  } else {
    // 非 HEIC/HEIF 的通道信息可由 -ping 读取；无法确认时不能默认不透明。
    if (inputProbe.hasAlpha === undefined) {
      return rejected('MALFORMED_IMAGE');
    }
    inputHasAlpha = inputProbe.hasAlpha;

    if (inputHasAlpha) {
      // 仍需实际像素判断 alpha 是否全不透明，供输出端区分编码器合法
      // 优化和真实透明丢失。
      const transparencyProbeTimeout = stepTimeout(
        deadline,
        ALPHA_PROBE_TIMEOUT_MS,
      );
      if (transparencyProbeTimeout === undefined) {
        return retryable('TIMED_OUT');
      }
      const opaqueResult = await probeOpaque(
        input,
        transparencyProbeTimeout,
        'MALFORMED_IMAGE',
      );
      if (opaqueResult.outcome !== 'PROBED') {
        return opaqueResult;
      }
      inputOpaque = opaqueResult.opaque;
    }
  }

  const swapped = inputProbe.orientation >= 5;
  const correctedWidth = swapped ? inputProbe.height : inputProbe.width;
  const correctedHeight = swapped ? inputProbe.width : inputProbe.height;

  const outputFormat = outputFormatFor(
    target,
    header.encoder,
    inputHasAlpha,
    correctedWidth,
    correctedHeight,
  );
  const outputMimeType = MIME_BY_FORMAT[outputFormat];
  const outputLimit =
    target === 'FULL'
      ? FULL_OUTPUT_LIMIT_BYTES
      : THUMBNAIL_OUTPUT_LIMIT_BYTES;

  // 解码前为最后一次输出探测保留上限，避免耗尽租约后再启动新容器。
  const outputProbeTimeoutCap = inputHasAlpha
    ? OUTPUT_TRANSPARENCY_PROBE_TIMEOUT_MS
    : OUTPUT_PROBE_TIMEOUT_MS;
  const outputProbeReserve = Math.min(
    outputProbeTimeoutCap,
    Math.max(0, deadline - Date.now()),
  );
  const decodeTimeout = stepTimeout(
    deadline,
    DECODE_TIMEOUT_MS,
    outputProbeReserve,
  );
  if (decodeTimeout === undefined) {
    return retryable('TIMED_OUT');
  }

  const processed = await runImageProcess(
    processingArgs(target, outputFormat),
    input,
    outputLimit,
    decodeTimeout,
  );
  if (processed.outcome !== 'SUCCEEDED') {
    switch (processed.outcome) {
      case 'DEPENDENCY_UNAVAILABLE':
        return retryable('DEPENDENCY_UNAVAILABLE');
      case 'TIMED_OUT':
        return retryable('TIMED_OUT');
      case 'SIGNALED':
        return retryable('SIGNALED');
      case 'DIMENSION_LIMIT_EXCEEDED':
        return rejected('PIXEL_LIMIT_EXCEEDED');
      case 'OUTPUT_LIMIT_EXCEEDED':
        return rejected('OUTPUT_TOO_LARGE');
      case 'REJECTED':
        return rejected('DECODE_FAILED');
    }
  }
  if (processed.bytes.byteLength === 0) {
    return rejected('OUTPUT_INVALID');
  }

  const outputProbeTimeout = stepTimeout(deadline, outputProbeTimeoutCap);
  if (outputProbeTimeout === undefined) {
    return retryable('TIMED_OUT');
  }
  const outputProbeResult = await probeImage(
    inputHasAlpha ? IDENTIFY_TRANSPARENCY_ARGS : IDENTIFY_ARGS,
    processed.bytes,
    outputProbeTimeout,
    'OUTPUT_INVALID',
  );
  if (outputProbeResult.outcome !== 'PROBED') {
    return outputProbeResult;
  }
  const outputProbe = outputProbeResult.probe;

  const expected = expectedOutputSize(
    target,
    correctedWidth,
    correctedHeight,
  );
  if (
    !outputMatches(
      outputProbe,
      outputFormat,
      expected.width,
      expected.height,
      expected.tolerance,
      target === 'THUMBNAIL' ? THUMBNAIL_EDGE : undefined,
    )
  ) {
    return rejected('OUTPUT_INVALID');
  }
  if (
    !outputPreservesTransparency(outputProbe, inputHasAlpha, inputOpaque)
  ) {
    return rejected('OUTPUT_INVALID');
  }

  return {
    outcome: 'SUCCEEDED',
    mimeType: outputMimeType,
    width: outputProbe.width,
    height: outputProbe.height,
    bytes: processed.bytes,
  };
}

type IdentifyResult =
  | { outcome: 'IDENTIFIED'; bytes: Buffer }
  | { outcome: 'REJECTED'; reason: MediaImageCodecRejection }
  | { outcome: 'RETRYABLE'; reason: MediaImageCodecRetryReason };

async function probeImage(
  args: readonly string[],
  bytes: Buffer,
  timeoutMs: number,
  malformedReason: MediaImageCodecRejection,
): Promise<ProbeResult> {
  const result = await runIdentify(args, bytes, timeoutMs, malformedReason);
  if (result.outcome !== 'IDENTIFIED') {
    return result;
  }

  const probe = parseProbe(result.bytes);
  return probe === undefined
    ? { outcome: 'REJECTED', reason: malformedReason }
    : { outcome: 'PROBED', probe };
}

async function probeTransparency(
  bytes: Buffer,
  timeoutMs: number,
  malformedReason: MediaImageCodecRejection,
): Promise<TransparencyResult> {
  const result = await runIdentify(
    IDENTIFY_CHANNELS_ARGS,
    bytes,
    timeoutMs,
    malformedReason,
  );
  if (result.outcome !== 'IDENTIFIED') {
    return result;
  }

  const transparency = parseTransparency(result.bytes);
  return transparency === undefined
    ? { outcome: 'REJECTED', reason: malformedReason }
    : { outcome: 'PROBED', transparency };
}

async function probeOpaque(
  bytes: Buffer,
  timeoutMs: number,
  malformedReason: MediaImageCodecRejection,
): Promise<OpaqueResult> {
  const result = await runIdentify(
    IDENTIFY_OPAQUE_ARGS,
    bytes,
    timeoutMs,
    malformedReason,
  );
  if (result.outcome !== 'IDENTIFIED') {
    return result;
  }

  const line = singleOutputLine(result.bytes);
  const opaque = line === undefined ? undefined : parseOpaqueValue(line);
  return opaque === undefined
    ? { outcome: 'REJECTED', reason: malformedReason }
    : { outcome: 'PROBED', opaque };
}

async function runIdentify(
  args: readonly string[],
  bytes: Buffer,
  timeoutMs: number,
  malformedReason: MediaImageCodecRejection,
): Promise<IdentifyResult> {
  // 只有固定 IDENTIFY_ARGS（-ping）允许 ImageMagick 读完头后提前关闭
  // stdin；+ping 探测和实际转码仍按严格写入处理，输出由本文件解析。
  const result = await runImageProcess(
    args,
    bytes,
    PROBE_OUTPUT_LIMIT_BYTES,
    timeoutMs,
    args === IDENTIFY_ARGS,
  );

  switch (result.outcome) {
    case 'SUCCEEDED':
      return { outcome: 'IDENTIFIED', bytes: result.bytes };
    case 'DEPENDENCY_UNAVAILABLE':
      return { outcome: 'RETRYABLE', reason: 'DEPENDENCY_UNAVAILABLE' };
    case 'TIMED_OUT':
      return { outcome: 'RETRYABLE', reason: 'TIMED_OUT' };
    case 'SIGNALED':
      return { outcome: 'RETRYABLE', reason: 'SIGNALED' };
    case 'DIMENSION_LIMIT_EXCEEDED':
      return { outcome: 'REJECTED', reason: 'PIXEL_LIMIT_EXCEEDED' };
    case 'OUTPUT_LIMIT_EXCEEDED':
    case 'REJECTED':
      return { outcome: 'REJECTED', reason: malformedReason };
  }
}

// ImageMagick 7 的 %[channels] 固定为“颜色空间助记符 + 可选 a + 空格 +
// 总通道数.元通道数”，例如 srgba 4.0、srgb 3.0、graya 2.0。alpha 只由
// 助记符末尾的 a 表示，不能对整段字符串做末尾字符判断，也不能把 gray
// 当作 alpha。
const CHANNEL_COLORSPACES = new Set([
  'adobe98',
  'cat02lms',
  'cielab',
  'cmy',
  'cmyk',
  'displayp3',
  'gray',
  'hcl',
  'hclp',
  'hsb',
  'hsi',
  'hsl',
  'hsv',
  'hwb',
  'jzazbz',
  'lab',
  'lch',
  'lchab',
  'lchuv',
  'lineargray',
  'lms',
  'log',
  'luv',
  'ohta',
  'oklab',
  'oklch',
  'prophoto',
  'rec601ycbcr',
  'rec709ycbcr',
  'rgb',
  'scrgb',
  'srgb',
  'transparent',
  'xyy',
  'xyz',
  'ycbcr',
  'ycc',
  'ydbdr',
  'yiq',
  'ypbpr',
  'yuv',
]);

function parseProbe(output: Buffer): ImageProbe | undefined {
  // identify 对多帧文件会输出多行；只接受唯一一帧，不能只信 %n。
  const line = singleOutputLine(output);
  if (line === undefined) {
    return undefined;
  }

  const fields = line.split('|');
  if (fields.length !== 6 && fields.length !== 7) {
    return undefined;
  }

  const format = normalizeFormat(fields[0]);
  const frames = parsePositiveInteger(fields[1]);
  const width = parsePositiveInteger(fields[2]);
  const height = parsePositiveInteger(fields[3]);
  const orientation = parseOrientation(fields[4]);
  const hasAlpha = parseChannels(fields[5]);
  const opaque = fields.length === 7 ? parseOpaqueValue(fields[6]) : undefined;

  if (
    format === undefined ||
    frames === undefined ||
    width === undefined ||
    height === undefined ||
    orientation === undefined ||
    (fields.length === 7 && opaque === undefined) ||
    (hasAlpha === false && opaque === false)
  ) {
    return undefined;
  }

  // hasAlpha 为 undefined 时由调用处决定：HEIC/HEIF 会由完整探测覆盖，
  // 其他输入和输出探测必须已确认通道，否则拒绝。
  return {
    format,
    frames,
    width,
    height,
    orientation,
    hasAlpha,
    opaque,
  };
}

function parseTransparency(output: Buffer): ImageTransparency | undefined {
  const line = singleOutputLine(output);
  if (line === undefined) {
    return undefined;
  }

  const fields = line.split('|');
  if (fields.length !== 2) {
    return undefined;
  }

  const hasAlpha = parseChannels(fields[0]);
  const opaque = parseOpaqueValue(fields[1]);
  if (
    hasAlpha === undefined ||
    opaque === undefined ||
    (hasAlpha === false && opaque === false)
  ) {
    return undefined;
  }

  return { hasAlpha, opaque };
}

function singleOutputLine(output: Buffer): string | undefined {
  const text = output.toString('utf8').trim();
  if (text === '') {
    return undefined;
  }

  const lines = text.split(/\r?\n/);
  return lines.length === 1 ? lines[0] : undefined;
}

function parseChannels(value: string): boolean | undefined {
  const match = /^([a-z0-9]+)[ ]+([0-9]+)\.([0-9]+)$/i.exec(value.trim());
  if (match === null) {
    return undefined;
  }

  const mnemonic = match[1].toLowerCase();
  const totalChannels = Number(match[2]);
  const metaChannels = Number(match[3]);
  if (
    !Number.isSafeInteger(totalChannels) ||
    totalChannels <= 0 ||
    !Number.isSafeInteger(metaChannels) ||
    metaChannels > totalChannels
  ) {
    return undefined;
  }

  if (CHANNEL_COLORSPACES.has(mnemonic)) {
    return false;
  }

  if (
    mnemonic.endsWith('a') &&
    CHANNEL_COLORSPACES.has(mnemonic.slice(0, -1))
  ) {
    return true;
  }

  return undefined;
}

function parseOpaqueValue(value: string): boolean | undefined {
  switch (value.trim().toLowerCase()) {
    case 'true':
      return true;
    case 'false':
      return false;
    default:
      return undefined;
  }
}

function headerRejection(
  reason: MediaImageHeaderRejection,
): MediaImageCodecRejection {
  switch (reason) {
    case 'ANIMATED':
    case 'SEQUENCE':
      return 'ANIMATED';
    case 'CONTENT_MISMATCH':
      return 'CONTENT_MISMATCH';
    case 'UNSUPPORTED_DECLARED_MIME':
    case 'AVIF':
    case 'UNSUPPORTED_HEIF_BRAND':
      return 'UNSUPPORTED_FORMAT';
    case 'MALFORMED_HEADER':
      return 'MALFORMED_IMAGE';
  }
}

function formatMatchesEncoder(
  format: ProbeFormat,
  encoder: MediaImageMagickEncoder,
): boolean {
  return encoder === 'HEIC' ? format === 'HEIC' : format === encoder;
}

function outputFormatFor(
  target: MediaImageCodecTarget,
  encoder: MediaImageMagickEncoder,
  hasAlpha: boolean,
  width: number,
  height: number,
): 'JPEG' | 'PNG' | 'WEBP' {
  if (target === 'THUMBNAIL') {
    return 'WEBP';
  }
  if (encoder === 'HEIC') {
    if (hasAlpha) {
      return 'PNG';
    }
    // 尺寸已按方向纠正，与 -auto-orient 后实际编码的宽高一致。
    return width > JPEG_MAX_DIMENSION || height > JPEG_MAX_DIMENSION
      ? 'PNG'
      : 'JPEG';
  }
  return encoder;
}

function processingArgs(
  target: MediaImageCodecTarget,
  format: 'JPEG' | 'PNG' | 'WEBP',
): readonly string[] {
  if (target === 'THUMBNAIL') {
    return THUMBNAIL_ARGS;
  }
  switch (format) {
    case 'JPEG':
      return FULL_JPEG_ARGS;
    case 'PNG':
      return FULL_PNG_ARGS;
    case 'WEBP':
      return FULL_WEBP_ARGS;
  }
}

function expectedOutputSize(
  target: MediaImageCodecTarget,
  width: number,
  height: number,
): { width: number; height: number; tolerance: number } {
  if (target === 'FULL') {
    return { width, height, tolerance: 0 };
  }

  const longest = Math.max(width, height);
  if (longest <= THUMBNAIL_EDGE) {
    return { width, height, tolerance: 0 };
  }

  const scale = THUMBNAIL_EDGE / longest;
  return {
    width: Math.max(1, Math.round(width * scale)),
    height: Math.max(1, Math.round(height * scale)),
    // ImageMagick 的等比缩放在取整上可能与 Math.round 相差 1 像素。
    tolerance: 1,
  };
}

function outputMatches(
  probe: ImageProbe,
  expectedFormat: 'JPEG' | 'PNG' | 'WEBP',
  expectedWidth: number,
  expectedHeight: number,
  tolerance: number,
  maxEdge: number | undefined,
): boolean {
  return (
    probe.format === expectedFormat &&
    probe.frames === 1 &&
    probe.orientation === 1 &&
    probe.hasAlpha !== undefined &&
    Math.abs(probe.width - expectedWidth) <= tolerance &&
    Math.abs(probe.height - expectedHeight) <= tolerance &&
    probe.width <= MAX_DIMENSION &&
    probe.height <= MAX_DIMENSION &&
    (maxEdge === undefined || Math.max(probe.width, probe.height) <= maxEdge)
  );
}

// 输入确有透明像素时，正式图和缩略图都必须仍有 alpha 且不是全不透明。
// 输入 alpha 全不透明时，编码器丢弃无用的 alpha 属于合法优化，不能拒绝。
function outputPreservesTransparency(
  probe: ImageProbe,
  inputHasAlpha: boolean,
  inputOpaque: boolean | undefined,
): boolean {
  if (!inputHasAlpha) {
    return true;
  }
  if (inputOpaque === undefined) {
    return false;
  }
  if (inputOpaque) {
    return true;
  }
  return probe.hasAlpha === true && probe.opaque === false;
}

function normalizeFormat(value: string): ProbeFormat | undefined {
  switch (value.trim().toUpperCase()) {
    case 'JPEG':
    case 'JPG':
      return 'JPEG';
    case 'PNG':
      return 'PNG';
    case 'WEBP':
      return 'WEBP';
    case 'HEIC':
    case 'HEIF':
      return 'HEIC';
    default:
      return undefined;
  }
}

function parsePositiveInteger(value: string): number | undefined {
  const text = value.trim();
  if (!/^\d+$/.test(text)) {
    return undefined;
  }
  const parsed = Number(text);
  return Number.isSafeInteger(parsed) && parsed > 0 ? parsed : undefined;
}

function parseOrientation(value: string): number | undefined {
  switch (value.trim().toLowerCase().replace(/[^a-z]/g, '')) {
    case '':
    case 'undefined':
    case 'topleft':
      return 1;
    case 'topright':
      return 2;
    case 'bottomright':
      return 3;
    case 'bottomleft':
      return 4;
    case 'lefttop':
      return 5;
    case 'righttop':
      return 6;
    case 'rightbottom':
      return 7;
    case 'leftbottom':
      return 8;
    default:
      return undefined;
  }
}

function stepTimeout(
  deadline: number,
  cap: number,
  reserve = 0,
): number | undefined {
  const remaining = deadline - Date.now() - reserve;
  return remaining < MIN_STEP_TIMEOUT_MS
    ? undefined
    : Math.min(cap, remaining);
}

function rejected(reason: MediaImageCodecRejection): MediaImageCodecResult {
  return { outcome: 'REJECTED', reason };
}

function retryable(
  reason: MediaImageCodecRetryReason,
): MediaImageCodecResult {
  return { outcome: 'RETRYABLE', reason };
}
