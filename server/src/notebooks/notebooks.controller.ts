import {
  Controller,
  Get,
  Headers,
  HttpCode,
  Param,
  Post,
  Query,
} from '@nestjs/common';
import { parseIdempotencyKey } from '../common/idempotency-key';
import {
  ArchiveNotebookQueryDto,
  ListNotebooksQueryDto,
  Notebook,
  NotebookIdParamDto,
  NotebookPage,
} from './notebooks.dto';
import { NotebooksService } from './notebooks.service';

@Controller('notebooks')
export class NotebooksController {
  constructor(private readonly notebooks: NotebooksService) {}

  @Get()
  list(
    @Headers('authorization') authorization: string | undefined,
    @Query() query: ListNotebooksQueryDto,
  ): Promise<NotebookPage> {
    return this.notebooks.list(authorization, query);
  }

  @Post(':id/archive')
  @HttpCode(200)
  archive(
    @Headers('authorization') authorization: string | undefined,
    @Headers('idempotency-key') idempotencyKey: string | undefined,
    @Param() params: NotebookIdParamDto,
    @Query() query: ArchiveNotebookQueryDto,
  ): Promise<Notebook> {
    return this.notebooks.archive(
      authorization,
      params.id,
      query.version,
      parseIdempotencyKey(idempotencyKey),
    );
  }
}
