import { Module } from "@nestjs/common";
import { APP_GUARD } from "@nestjs/core";
import { ThrottlerGuard, ThrottlerModule } from "@nestjs/throttler";
import { AppController } from "./app.controller";
import { PrismaService } from "./prisma.service";

import { AuthModule } from "./auth/auth.module";
import { StorageModule } from "./storage/storage.module";
import { SyncModule } from "./sync/sync.module";
import { AnalyticsModule } from "./analytics/analytics.module";

@Module({
  imports: [
    // Giới hạn mặc định 60 request/phút/IP cho mọi route (guard toàn cục bên dưới); auth.controller siết chặt login/register.
    // Bộ đếm nằm trong bộ nhớ của từng process: chạy nhiều instance thì mỗi instance đếm riêng.
    ThrottlerModule.forRoot([{ ttl: 60_000, limit: 60 }]),
    AuthModule,
    StorageModule,
    SyncModule,
    AnalyticsModule,
  ],
  controllers: [AppController],
  providers: [PrismaService, { provide: APP_GUARD, useClass: ThrottlerGuard }],
})
export class AppModule {}
