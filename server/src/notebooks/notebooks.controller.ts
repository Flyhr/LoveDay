import { Controller, Get, Headers, Query } from '@nestjs/common';
import { ListNotebooksQueryDto, NotebookPage } from './notebooks.dto';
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
}
