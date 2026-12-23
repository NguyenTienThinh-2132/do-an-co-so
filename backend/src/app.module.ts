import { FinanceModule } from './finance/finance.module.js';
import { TasksModule } from './tasks/tasks.module.js';
import { PrismaModule } from './prisma/prisma.module.js';
import { Module } from '@nestjs/common';
import { AppController } from './app.controller.js';
import { AppService } from './app.service.js';
import { AssistantModule } from './assistant/assistant.module.js';

@Module({
  imports: [PrismaModule, TasksModule, FinanceModule, AssistantModule],
  controllers: [AppController],
  providers: [AppService],
})
export class AppModule {}
