/**
 * Đọc secret ký JWT từ biến môi trường. Thiếu thì báo lỗi ngay, không dùng giá trị mặc định.
 * Chỉ gọi lúc khởi tạo provider: ở thời điểm import module, file .env chưa được nạp.
 */
export function requireJwtSecret(name: 'JWT_SECRET' | 'JWT_REFRESH_SECRET'): string {
  const value = process.env[name]?.trim();
  if (!value) {
    throw new Error(`Missing required environment variable: ${name}`);
  }
  // Hai secret trùng nhau thì chữ ký không còn phân biệt được access và refresh token
  if (name === 'JWT_REFRESH_SECRET' && value === process.env.JWT_SECRET?.trim()) {
    throw new Error('JWT_REFRESH_SECRET must differ from JWT_SECRET');
  }
  return value;
}
