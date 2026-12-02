import { Module } from "@nestjs/common";
import { ThrottlerModule } from "@nestjs/throttler";
import { AppController } from "./app.controller";
import { PrismaService } from "./prisma.service";

import { AuthModule } from "./auth/auth.module";
import { StorageModule } from "./storage/storage.module";
import { SyncModule } from "./sync/sync.module";
import { AnalyticsModule } from "./analytics/analytics.module";

@Module({
  imports: [
    // Giới hạn mặc định 60 request/phút/IP; auth.controller áp dụng guard và siết chặt login/register
    ThrottlerModule.forRoot([{ ttl: 60_000, limit: 60 }]),
    AuthModule,
    StorageModule,
    SyncModule,
    AnalyticsModule,
  ],
  controllers: [AppController],
  providers: [PrismaService],
})
export class AppModule {}
