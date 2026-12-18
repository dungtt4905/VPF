import { Injectable, OnModuleDestroy, OnModuleInit } from '@nestjs/common';
import { PrismaClient } from '@prisma/client';

@Injectable()
export class PrismaService extends PrismaClient implements OnModuleInit, OnModuleDestroy {
  async onModuleInit() {
    await this.$connect();
  }

  // Đóng kết nối khi tắt app (cần enableShutdownHooks ở main.ts): Railway redeploy gửi SIGTERM, không đóng thì kết nối treo trên DB
  async onModuleDestroy() {
    await this.$disconnect();
  }
}
