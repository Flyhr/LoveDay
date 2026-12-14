import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';

const IMAGE_PROCESSOR_IMAGE = 'loveday-image-processor:local';
const CONTAINER_NAME_PREFIX = 'loveday-image-process-';
const CONTAINER_REMOVE_TIMEOUT_MS = 5_000;
// 固定诊断行最长约 250 字节；尾部需覆盖跨块的消息和位置。
const STDERR_SCAN_TAIL_BYTES = 512;

// ImageMagick 7 的固定诊断片段。只扫描这些固定片段，stderr 原文不记录、
// 不回显、不返回；资源故障按可重试依赖故障处理，宽高策略和 HEIF 图像
// 面积限制按像素上限处理，其他非零退出才按明确的内容拒绝处理。
const RESOURCE_FAILURE_MARKERS = [
  'cache resources exhausted',
  'memory allocation failed',
  'pixel cache allocation failed',
  'unable to extend cache',
  'unable to extend pixel cache',
  'unable to open pixel cache',
  'unable to persist pixel cache',
  'unable to read pixel cache',
  'unable to write pixel cache',
  'time limit exceeded',
  'no space left on device',
  'disk quota exceeded',
] as const;

// ImageMagick 7 的宽高策略拒绝由 cache.c 的尺寸检查抛出，英文诊断为
// "width or height exceeds limit"；真实错误行以
// "@ error/cache.c/OpenPixelCache/<行>" 或 SetPixelCacheNexusPixels 结尾。
// png.c 的 iCCP 警告会夹带用户可控的 profile 名，即使含同名文字也没有
// cache 来源；要求来源位于行尾，避免把警告里的声明当成策略拒绝。
const DIMENSION_LIMIT_FAILURE_PATTERN =
  /width or height exceeds limit[^\r\n]*@ error\/cache\.c\/(?:openpixelcache|setpixelcachenexuspixels)\/\d+\.(?=\r?\n)/;

// libheif 的图像面积安全限制在固定策略下为 min(宽,高资源)^2，即
// 100000^2，高于产品总像素上限；命中时同样按像素上限处理。
const HEIF_IMAGE_SIZE_LIMIT_PATTERN =
  /security limit exceeded[^\r\n]*exceeds the maximum image size/;

// DECISIONS.md 的隔离调用约定：不挂载宿主目录或 Docker socket，只通过
// stdin/stdout 传图片。资源上限与镜像内 policy.xml 的起点保持一致。
const CONTAINER_RUN_ARGS = [
  'run',
  '--pull=never',
  '--rm',
  // 关闭 Docker 日志驱动，避免容器输出被写入守护进程日志。
  '--log-driver',
  'none',
  '-i',
  '--network',
  'none',
  '--read-only',
  '--tmpfs',
  '/tmp:rw,noexec,nosuid,nodev,size=1g',
  '--cap-drop',
  'ALL',
  '--security-opt',
  'no-new-privileges',
  '--pids-limit',
  '64',
  '--memory',
  '2g',
  '--memory-swap',
  '2g',
  '--cpus',
  '2',
] as const;

export type MediaImageContainerCleanup = 'CONFIRMED' | 'UNCONFIRMED';

export type MediaImageProcessResult =
  | { outcome: 'SUCCEEDED'; bytes: Buffer }
  | { outcome: 'REJECTED'; exitCode: number }
  | { outcome: 'DIMENSION_LIMIT_EXCEEDED' }
  | {
      outcome: 'OUTPUT_LIMIT_EXCEEDED';
      containerCleanup: MediaImageContainerCleanup;
    }
  | { outcome: 'TIMED_OUT'; containerCleanup: MediaImageContainerCleanup }
  | { outcome: 'SIGNALED'; containerCleanup: MediaImageContainerCleanup }
  | { outcome: 'DEPENDENCY_UNAVAILABLE' };

// 参数只作为固定镜像名后的 ImageMagick 参数。Docker 级参数、镜像、网络和
// 资源限制全部由本文件固定，调用方不能覆盖。
export function runImageProcess(
  args: readonly string[],
  input: Buffer,
  maxOutputBytes: number,
  timeoutMs: number,
  // 仅固定 identify -ping 只读探测允许子进程读完头后提前关闭 stdin；
  // +ping 探测和实际转码仍要求完整写入。
  allowExpectedPingStdinClose = false,
): Promise<MediaImageProcessResult> {
  return new Promise((resolve) => {
    const containerName = `${CONTAINER_NAME_PREFIX}${randomUUID().replaceAll('-', '')}`;
    const child = spawn(
      'docker',
      [
        ...CONTAINER_RUN_ARGS,
        '--name',
        containerName,
        IMAGE_PROCESSOR_IMAGE,
        ...args,
      ],
      {
        stdio: ['pipe', 'pipe', 'pipe'],
        shell: false,
        windowsHide: true,
      },
    );

    let settled = false;
    let terminating = false;
    let outputBytes = 0;
    const outputChunks: Buffer[] = [];
    let stdinClosedEarly = false;
    let stdinWriteFailed = false;
    let stdoutReadFailed = false;
    let stderrReadFailed = false;
    let resourceFailureDetected = false;
    let dimensionLimitDetected = false;
    let stderrTail = Buffer.alloc(0);

    const finish = (result: MediaImageProcessResult): void => {
      if (settled) {
        return;
      }
      settled = true;
      clearTimeout(timer);
      resolve(result);
    };

    const terminate = async (
      outcome: 'OUTPUT_LIMIT_EXCEEDED' | 'TIMED_OUT' | 'SIGNALED',
    ): Promise<void> => {
      if (terminating || settled) {
        return;
      }
      terminating = true;

      // 附加模式的 docker CLI 退出不保证容器停止；按本次随机容器名强制删除，
      // 删除进程本身也有上限，避免清理阶段无限等待。
      child.kill('SIGKILL');
      const removed = await removeContainer(containerName);
      finish({
        outcome,
        containerCleanup: removed ? 'CONFIRMED' : 'UNCONFIRMED',
      });
    };

    // 125/126/127 可能已经创建了容器但未成功启动，--rm 不一定能覆盖这种
    // 残留；按本次随机容器名做一次有界清理后再判定依赖不可用。
    const finishDependencyAfterCleanup = async (): Promise<void> => {
      if (settled || terminating) {
        return;
      }
      terminating = true;
      await removeContainer(containerName);
      finish({ outcome: 'DEPENDENCY_UNAVAILABLE' });
    };

    const timer = setTimeout(() => {
      void terminate('TIMED_OUT');
    }, timeoutMs);

    child.once('error', () => {
      if (terminating || settled) {
        return;
      }
      finish({ outcome: 'DEPENDENCY_UNAVAILABLE' });
    });

    child.stdout.on('data', (chunk: Buffer) => {
      if (terminating || settled) {
        return;
      }
      if (outputBytes + chunk.byteLength > maxOutputBytes) {
        void terminate('OUTPUT_LIMIT_EXCEEDED');
        return;
      }
      outputBytes += chunk.byteLength;
      outputChunks.push(chunk);
    });

    // 容器提前拒绝输入时 stdin 会关闭（POSIX 通常是 EPIPE，Windows 也可能
    // 报 ECONNRESET 或 EOF），这是预期路径；其他写失败说明输入未完整送达，
    // 不能静默当成内容拒绝。stdout 读错误会让已收到的字节不完整，close 为 0
    // 时也必须判失败，不能返回截断输出。
    child.stdin.on('error', (error: Error) => {
      const code = (error as NodeJS.ErrnoException).code;
      if (code === 'EPIPE' || code === 'ECONNRESET' || code === 'EOF') {
        stdinClosedEarly = true;
        return;
      }
      stdinWriteFailed = true;
    });
    child.stdout.on('error', () => {
      stdoutReadFailed = true;
    });
    child.stderr.on('error', () => {
      stderrReadFailed = true;
    });

    // 持续排空 stderr，只在固定大小的滚动尾部里匹配 ImageMagick 的固定
    // 资源错误、宽高策略和 HEIF 图像面积诊断，避免管道背压；尾部不记录、
    // 不回显。
    child.stderr.on('data', (chunk: Buffer) => {
      if (resourceFailureDetected) {
        return;
      }
      const scanBytes =
        stderrTail.length === 0 ? chunk : Buffer.concat([stderrTail, chunk]);
      const scanText = scanBytes.toString('latin1').toLowerCase();
      if (
        RESOURCE_FAILURE_MARKERS.some((marker) => scanText.includes(marker))
      ) {
        resourceFailureDetected = true;
        stderrTail = Buffer.alloc(0);
        return;
      }
      if (
        !dimensionLimitDetected &&
        (DIMENSION_LIMIT_FAILURE_PATTERN.test(scanText) ||
          (scanText.includes('heic.c') &&
            HEIF_IMAGE_SIZE_LIMIT_PATTERN.test(scanText)))
      ) {
        dimensionLimitDetected = true;
      }
      stderrTail = Buffer.from(
        scanBytes.subarray(
          Math.max(0, scanBytes.length - STDERR_SCAN_TAIL_BYTES),
        ),
      );
    });

    child.once('close', (code, signal) => {
      if (settled || terminating) {
        return;
      }
      if (signal !== null || (code !== null && code > 128)) {
        void terminate('SIGNALED');
        return;
      }
      if (code === 0) {
        // 流错误、资源错误或像素上限诊断时，即使 CLI 以 0 退出，输出也
        // 可能已被截断或不完整，不能当成成功发布。固定 -ping 只读探测
        // 允许 ImageMagick 读完头后提前关闭 stdin，但其输出仍由 codec
        // 严格解析；其他调用路径的早关仍是依赖故障。
        if (
          stdoutReadFailed ||
          stdinWriteFailed ||
          (stdinClosedEarly && !allowExpectedPingStdinClose) ||
          stderrReadFailed ||
          resourceFailureDetected
        ) {
          finish({ outcome: 'DEPENDENCY_UNAVAILABLE' });
          return;
        }
        if (dimensionLimitDetected) {
          finish({ outcome: 'DIMENSION_LIMIT_EXCEEDED' });
          return;
        }
        finish({
          outcome: 'SUCCEEDED',
          bytes: Buffer.concat(outputChunks, outputBytes),
        });
        return;
      }
      if (code === null || code === 125 || code === 126 || code === 127) {
        void finishDependencyAfterCleanup();
        return;
      }
      if (stdinWriteFailed || stdoutReadFailed || stderrReadFailed) {
        finish({ outcome: 'DEPENDENCY_UNAVAILABLE' });
        return;
      }
      // ImageMagick 资源限制通常同样以非零退出；固定标记命中时按可重试
      // 依赖故障处理。资源故障优先于像素上限诊断，未命中两者才保留为
      // 明确的内容拒绝。
      if (resourceFailureDetected) {
        finish({ outcome: 'DEPENDENCY_UNAVAILABLE' });
        return;
      }
      if (dimensionLimitDetected) {
        finish({ outcome: 'DIMENSION_LIMIT_EXCEEDED' });
        return;
      }
      finish({ outcome: 'REJECTED', exitCode: code });
    });

    child.stdin.end(input);
  });
}

function removeContainer(containerName: string): Promise<boolean> {
  return new Promise((resolve) => {
    let settled = false;
    let timer: NodeJS.Timeout | undefined;

    const finish = (removed: boolean): void => {
      if (settled) {
        return;
      }
      settled = true;
      if (timer !== undefined) {
        clearTimeout(timer);
      }
      resolve(removed);
    };

    const remove = spawn('docker', ['rm', '-f', containerName], {
      stdio: 'ignore',
      shell: false,
      windowsHide: true,
    });

    timer = setTimeout(() => {
      remove.kill('SIGKILL');
      finish(false);
    }, CONTAINER_REMOVE_TIMEOUT_MS);

    remove.once('error', () => finish(false));
    remove.once('close', (code) => finish(code === 0));
  });
}
