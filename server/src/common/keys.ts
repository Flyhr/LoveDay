import { ConfigurationError } from './configuration-error';

export function readBase64Key(name: string, expectedBytes: number): Buffer {
  const value = process.env[name];
  if (!value) {
    throw new ConfigurationError(`${name} is not configured`);
  }

  const key = Buffer.from(value, 'base64');
  if (key.length !== expectedBytes) {
    throw new ConfigurationError(
      `${name} must decode to exactly ${expectedBytes} bytes`,
    );
  }

  return key;
}
