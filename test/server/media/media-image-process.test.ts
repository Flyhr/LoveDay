import { EventEmitter } from 'node:events';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const spawnMock = vi.hoisted(() => vi.fn());

vi.mock('node:child_process', () => ({ spawn: spawnMock }));

import { runImageProcess } from '../../../server/src/media/media-image-process';

class FakeChild extends EventEmitter {
  readonly stdout = new EventEmitter();
  readonly stderr = new EventEmitter();
  readonly stdin = Object.assign(new EventEmitter(), { end: vi.fn() });
  readonly kill = vi.fn();
}

function startProcess() {
  const promise = runImageProcess(
    ['identify', '-'],
    Buffer.from('input'),
    1_024,
    5_000,
  );
  const child = spawnMock.mock.results[0]?.value as FakeChild;
  return { promise, child };
}

beforeEach(() => {
  spawnMock.mockReset();
  spawnMock.mockImplementation(() => new FakeChild());
});

describe('runImageProcess dimension limit detection', () => {
  it('maps the ImageMagick cache dimension failure to a policy rejection', async () => {
    const { promise, child } = startProcess();
    child.stderr.emit(
      'data',
      Buffer.from(
        'identify: width or height exceeds limit `100001x1` @ error/cache.c/OpenPixelCache/1234.\n',
      ),
    );
    child.emit('close', 0, null);
    await expect(promise).resolves.toEqual({
      outcome: 'DIMENSION_LIMIT_EXCEEDED',
    });
  });

  it('detects the failure when stderr is split across chunks', async () => {
    const { promise, child } = startProcess();
    child.stderr.emit(
      'data',
      Buffer.from('width or height exceeds limit @ error/cache.c/OpenPixelCache/12.'),
    );
    child.stderr.emit('data', Buffer.from('\n'));
    child.emit('close', 0, null);
    await expect(promise).resolves.toEqual({
      outcome: 'DIMENSION_LIMIT_EXCEEDED',
    });
  });

  it('does not treat an iCCP warning containing the same words as a policy rejection', async () => {
    const { promise, child } = startProcess();
    child.stderr.emit(
      'data',
      Buffer.from(
        'identify: iCCP: known incorrect sRGB profile; width or height exceeds limit in profile metadata @ error/png.c/ReadImage/5678.\n',
      ),
    );
    child.emit('close', 1, null);
    await expect(promise).resolves.toEqual({
      outcome: 'REJECTED',
      exitCode: 1,
    });
  });

  it('requires the cache error location to end the line', async () => {
    const { promise, child } = startProcess();
    child.stderr.emit(
      'data',
      Buffer.from(
        'width or height exceeds limit @ error/cache.c/OpenPixelCache/12. trailing text\n',
      ),
    );
    child.emit('close', 1, null);
    await expect(promise).resolves.toEqual({
      outcome: 'REJECTED',
      exitCode: 1,
    });
  });
});

describe('runImageProcess normal outcomes', () => {
  it('returns stdout bytes on a successful exit', async () => {
    const { promise, child } = startProcess();
    child.stdout.emit('data', Buffer.from('output'));
    child.emit('close', 0, null);
    await expect(promise).resolves.toEqual({
      outcome: 'SUCCEEDED',
      bytes: Buffer.from('output'),
    });
  });

  it('reports a dependency failure when docker cannot be spawned', async () => {
    spawnMock.mockImplementation(() => {
      const child = new FakeChild();
      queueMicrotask(() => child.emit('error', new Error('spawn failed')));
      return child;
    });
    const promise = runImageProcess(['identify', '-'], Buffer.alloc(0), 1_024, 5_000);
    await expect(promise).resolves.toEqual({
      outcome: 'DEPENDENCY_UNAVAILABLE',
    });
  });
});
