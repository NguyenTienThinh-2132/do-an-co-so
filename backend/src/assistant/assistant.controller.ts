import {
  Body,
  Controller,
  Get,
  Header,
  HttpCode,
  Inject,
  Post,
  Res,
} from '@nestjs/common';
import type { Response } from 'express';
import { AssistantService } from './assistant.service.js';

@Controller('assistant')
export class AssistantController {
  constructor(
    @Inject(AssistantService) private readonly service: AssistantService,
  ) {}

  @Get('status')
  @Header('Cache-Control', 'no-store')
  status() {
    const provider = this.service.provider;
    return { enabled: provider !== null, ...(provider && { provider }) };
  }

  @Post('reply')
  @HttpCode(200)
  async reply(
    @Body() body: unknown,
    @Res({ passthrough: true }) response: Response,
  ) {
    const request = new AbortController();
    const disconnect = () => request.abort();
    response.once('close', disconnect);
    try {
      return { text: await this.service.reply(body, request.signal) };
    } finally {
      response.off('close', disconnect);
    }
  }
}
