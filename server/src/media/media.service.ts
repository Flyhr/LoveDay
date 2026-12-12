import { Injectable } from '@nestjs/common';
import { AuthRateLimitService } from '../auth/auth-rate-limit.service';
import { AuthService } from '../auth/auth.service';
import { rethrowDependencyError } from '../common/database-error';
import { DatabaseService } from '../database/database.service';
import { validateMediaDeclaration } from './media-declaration';
import { initMediaUpload } from './media-init';
import type { MediaInitDto } from './media.dto';

@Injectable()
export class MediaService {
  constructor(
    private readonly database: DatabaseService,
    private readonly auth: AuthService,
    private readonly rateLimit: AuthRateLimitService,
  ) {}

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
}
