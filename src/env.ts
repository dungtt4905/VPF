/** Nạp file .env nếu có. Thiếu file thì dùng biến môi trường của hệ thống (Railway, Docker...). */
export function loadEnvIfPresent(path?: string) {
  try {
    process.loadEnvFile(path);
  } catch (e) {
    if ((e as NodeJS.ErrnoException).code !== "ENOENT") throw e;
  }
}

// Biến bắt buộc để server chạy đúng. PORT không bắt buộc (mặc định 3000), CORS_ORIGINS có thể để trống.
export const REQUIRED_ENV = [
  "DATABASE_URL",
  "JWT_SECRET",
  "JWT_REFRESH_SECRET",
  "S3_ENDPOINT",
  "S3_REGION",
  "S3_ACCESS_KEY",
  "S3_SECRET_KEY",
  "S3_BUCKET",
  "S3_PUBLIC_BASE_URL",
] as const;

/** Báo một lần tất cả biến còn thiếu, ngay lúc khởi động (thay vì lỗi rời rạc ở từng module hoặc khi có request đầu tiên). */
export function assertRequiredEnv(env: NodeJS.ProcessEnv = process.env) {
  const missing = REQUIRED_ENV.filter((name) => !env[name]?.trim());
  if (missing.length > 0) {
    throw new Error(`Missing required environment variables: ${missing.join(", ")}`);
  }
}
