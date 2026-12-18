import "reflect-metadata";
import "./load-env"; // phải đứng trước các import khác để .env được nạp trước
import { NestFactory } from "@nestjs/core";
import { NestExpressApplication } from "@nestjs/platform-express";
import { ValidationPipe } from "@nestjs/common";
import { AppModule } from "./app.module";
import { PrismaService } from "./prisma.service";
import { seedSystemCategories } from "./system-categories";
import { assertRequiredEnv } from "./env";

async function bootstrap() {
  assertRequiredEnv();

  // Tự cấu hình body parser để nâng giới hạn JSON: mặc định 100 KB, mà một lô push 100 bản ghi dài (ghi chú ~300 ký tự)
  // đã ~90 KB. 1 MB dư ~11 lần cho lô 100 bản ghi nhưng vẫn đủ nhỏ để không thành cửa ngõ gửi dữ liệu khổng lồ.
  const app = await NestFactory.create<NestExpressApplication>(AppModule, { bodyParser: false });
  app.useBodyParser("json", { limit: "1mb" });

  // Danh mục hệ thống do server giữ; giao dịch của app tham chiếu tới chúng nên phải có trước khi nhận request
  await seedSystemCategories(app.get(PrismaService, { strict: false }));

  // Để Nest gọi onModuleDestroy (đóng DB) khi nhận SIGTERM lúc Railway redeploy
  app.enableShutdownHooks();

  // Server chạy sau proxy của Railway: lấy IP thật của client để giới hạn tần suất đúng
  app.getHttpAdapter().getInstance().set("trust proxy", 1);

  // App mobile không gửi header Origin nên không bị CORS chặn. Chỉ mở cho web origin khai báo trong CORS_ORIGINS
  // (phân tách bằng dấu phẩy); không khai báo thì không cho trình duyệt nào gọi cross-origin.
  const corsOrigins = (process.env.CORS_ORIGINS ?? "").split(",").map((o) => o.trim()).filter(Boolean);
  app.enableCors({ origin: corsOrigins });

  // Bật Validate DTO
  app.useGlobalPipes(new ValidationPipe({ whitelist: true, transform: true }));

  const rawPort = (process.env.PORT ?? "").trim();
  const parsedPort = rawPort.length > 0 ? Number(rawPort) : Number.NaN;
  const port = Number.isFinite(parsedPort) && parsedPort >= 0 && parsedPort <= 65535 ? parsedPort : 3000;

  // Ràng buộc IPv4 (0.0.0.0) để tránh lỗi adb reverse tcp IPv6
  await app.listen(port, '0.0.0.0');
  console.log(`Server running at http://0.0.0.0:${port}`);
}

bootstrap().catch((error) => {
  console.error("Failed to start server", error);
  process.exit(1);
});
