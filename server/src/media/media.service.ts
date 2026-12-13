import { Injectable } from '@nestjs/common';
import { AuthRateLimitService } from '../auth/auth-rate-limit.service';
import { AuthService } from '../auth/auth.service';
import { mediaNotReady, notFound } from '../common/api-error';
import { rethrowDependencyError } from '../common/database-error';
import { DatabaseService } from '../database/database.service';
import { cancelMediaUpload } from './media-cancel';
import { completeMediaUpload } from './media-complete';
import { validateMediaDeclaration } from './media-declaration';
import {
  imageObjectKey,
  imageThumbnailObjectKey,
  signMediaDownload,
} from './media-download-signer';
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

      const media = toMedia(row);
      // 正式图片与缩略图键均由日记本和媒体 UUID 派生；任一不符或已过
      // 未绑定保留期时不签发缩略图链接，其余字段仍按普通详情返回。
      if (
        row.kind !== 'IMAGE' ||
        row.status !== 'READY' ||
        row.unbound_expired ||
        row.thumb_status !== 'READY' ||
        row.object_key !== imageObjectKey(row.notebook_id, row.id) ||
        row.thumbnail_key !== imageThumbnailObjectKey(row.notebook_id, row.id)
      ) {
        return media;
      }

      const thumbnail = await signMediaDownload(
        {
          notebookId: row.notebook_id,
          mediaId: row.id,
          kind: 'thumbnail',
        },
        new Date(),
      );
      return { ...media, thumbnailUrl: thumbnail.downloadUrl };
    } catch (error) {
      rethrowDependencyError(error);
    }
  }

  async download(
    authorization: string | undefined,
    mediaId: string,
  ): Promise<{ downloadUrl: string; expiresIn: number }> {
    try {
      const identity = await this.auth.authenticate(authorization);
      await this.rateLimit.consumeMediaDownload(identity.userId);

      const row = await readableMediaQuery(
        this.database.db,
        identity.userId,
        mediaId,
      ).executeTakeFirst();
      if (!row || row.unbound_expired) {
        throw notFound();
      }
      if (row.status !== 'READY') {
        throw mediaNotReady();
      }
      // 只签正式图片对象；隔离区对象、缩略图和其他种类不在此接口签发。
      if (
        row.kind !== 'IMAGE' ||
        row.object_key !== imageObjectKey(row.notebook_id, row.id)
      ) {
        throw notFound();
      }

      return await signMediaDownload(
        {
          notebookId: row.notebook_id,
          mediaId: row.id,
          kind: 'original',
        },
        new Date(),
      );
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
