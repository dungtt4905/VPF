import { Module } from '@nestjs/common';
import { PrismaService } from './prisma.service';

// Một PrismaService (một pool kết nối) dùng chung cho cả ứng dụng; module nào cần thì import PrismaModule.
@Module({
  providers: [PrismaService],
  exports: [PrismaService],
})
export class PrismaModule {}
