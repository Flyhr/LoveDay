import { Injectable } from '@nestjs/common';
import { AuthRateLimitService } from '../auth/auth-rate-limit.service';
import { AuthService } from '../auth/auth.service';
import { notFound } from '../common/api-error';
import { rethrowDependencyError } from '../common/database-error';
import { DatabaseService } from '../database/database.service';
import { cancelMediaUpload } from './media-cancel';
import { completeMediaUpload } from './media-complete';
import { validateMediaDeclaration } from './media-declaration';
import { initMediaUpload } from './media-init';
import { toMedia } from './media.mapper';
import { readableMediaQuery } from './media-query';
import type { Media, MediaInitDto } from './media.dto';

@Injectable()
export class MediaService {
  constructor(
    private readonly database: DatabaseService,
    private readonly auth: AuthService,
    private readonly rateLimit: AuthRateLimitService,
  ) {}

  async get(
    authorization: string | undefined,
    mediaId: string,
  ): Promise<Media> {
    try {
      const identity = await this.auth.authenticate(authorization);
      await this.rateLimit.consumeMediaGet(identity.userId);

      const row = await readableMediaQuery(
        this.database.db,
        identity.userId,
        mediaId,
      ).executeTakeFirst();
      if (!row) {
        throw notFound();
      }
      return toMedia(row);
    } catch (error) {
      rethrowDependencyError(error);
    }
  }

  async init(
    authorization: string | undefined,
    input: MediaInitDto,
    key: string,
  ) {
    try {
      const identity = await this.auth.authenticate(authorization);
      await this.rateLimit.consumeMediaInit(identity.userId);
      validateMediaDeclaration(input);

      return await this.database.db.transaction().execute((transaction) =>
        initMediaUpload(transaction, identity.userId, key, input),
      );
    } catch (error) {
      rethrowDependencyError(error);
    }
  }

  async complete(
    authorization: string | undefined,
    mediaId: string,
    version: number,
    key: string,
  ): Promise<Media> {
    try {
      const identity = await this.auth.authenticate(authorization);
      await this.rateLimit.consumeMediaComplete(identity.userId);

      return await completeMediaUpload(
        this.database.db,
        identity.userId,
        mediaId,
        version,
        key,
      );
    } catch (error) {
      rethrowDependencyError(error);
    }
  }

  async delete(
    authorization: string | undefined,
    mediaId: string,
    version: number,
    key: string,
  ): Promise<Media> {
    try {
      const identity = await this.auth.authenticate(authorization);
      await this.rateLimit.consumeMediaDelete(identity.userId);

      return await cancelMediaUpload(
        this.database.db,
        identity.userId,
        mediaId,
        version,
        key,
      );
    } catch (error) {
      rethrowDependencyError(error);
    }
  }
}
