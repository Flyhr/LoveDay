import { beforeEach, describe, expect, it, vi } from 'vitest';
import { buildPng } from '../support/media-fixtures';

const runImageProcessMock = vi.hoisted(() => vi.fn());

vi.mock('../../../server/src/media/media-image-process', () => ({
  runImageProcess: runImageProcessMock,
}));

import { processMediaImage } from '../../../server/src/media/media-image-codec';

beforeEach(() => {
  runImageProcessMock.mockReset();
});

describe('processMediaImage PNG early dimension check', () => {
  it('rejects a single side of 100001 before spawning the processor', async () => {
    const png = buildPng({ width: 100_001, height: 1 });
    await expect(
      processMediaImage(png, 'image/png', 'FULL'),
    ).resolves.toEqual({
      outcome: 'REJECTED',
      reason: 'PIXEL_LIMIT_EXCEEDED',
    });
    expect(runImageProcessMock).not.toHaveBeenCalled();
  });

  it('rejects a height of 100001 before spawning the processor', async () => {
    const png = buildPng({ width: 1, height: 100_001 });
    await expect(
      processMediaImage(png, 'image/png', 'THUMBNAIL'),
    ).resolves.toEqual({
      outcome: 'REJECTED',
      reason: 'PIXEL_LIMIT_EXCEEDED',
    });
    expect(runImageProcessMock).not.toHaveBeenCalled();
  });

  it('does not reject 100000 early and proceeds to the processor', async () => {
    runImageProcessMock.mockResolvedValue({
      outcome: 'DEPENDENCY_UNAVAILABLE',
    });
    const png = buildPng({ width: 100_000, height: 1 });
    await expect(
      processMediaImage(png, 'image/png', 'FULL'),
    ).resolves.toEqual({
      outcome: 'RETRYABLE',
      reason: 'DEPENDENCY_UNAVAILABLE',
    });
    expect(runImageProcessMock).toHaveBeenCalledTimes(1);
    expect(runImageProcessMock.mock.calls[0]?.[0]).toContain('identify');
  });
});

describe('processMediaImage total pixel limit', () => {
  it('rejects a PNG above 40,000,000 pixels after input probing', async () => {
    runImageProcessMock.mockResolvedValueOnce({
      outcome: 'SUCCEEDED',
      bytes: Buffer.from('PNG|1|8000|5001|Undefined|srgb 3.0'),
    });
    const png = buildPng({ width: 8000, height: 5001 });
    await expect(
      processMediaImage(png, 'image/png', 'FULL'),
    ).resolves.toEqual({
      outcome: 'REJECTED',
      reason: 'PIXEL_LIMIT_EXCEEDED',
    });
    expect(runImageProcessMock).toHaveBeenCalledTimes(1);
    expect(runImageProcessMock.mock.calls[0]?.[0]).toContain('identify');
  });

  it('allows exactly 40,000,000 pixels to reach processing', async () => {
    runImageProcessMock
      .mockResolvedValueOnce({
        outcome: 'SUCCEEDED',
        bytes: Buffer.from('PNG|1|8000|5000|Undefined|srgb 3.0'),
      })
      .mockResolvedValueOnce({
        outcome: 'DEPENDENCY_UNAVAILABLE',
      });
    const png = buildPng({ width: 8000, height: 5000 });
    await expect(
      processMediaImage(png, 'image/png', 'FULL'),
    ).resolves.toEqual({
      outcome: 'RETRYABLE',
      reason: 'DEPENDENCY_UNAVAILABLE',
    });
    expect(runImageProcessMock).toHaveBeenCalledTimes(2);
  });
});
