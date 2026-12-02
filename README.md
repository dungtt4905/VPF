# VPF

Ứng dụng quản lý chi tiêu cá nhân, offline-first.

- `mobile/`: app Flutter (Isar làm DB cục bộ, flutter_bloc, go_router, dio). Xem `mobile/README.md`.
- `src/`: backend NestJS 11 + Prisma 6 + PostgreSQL (module `auth`, `sync`, `storage`, `analytics`).
- Ảnh giao dịch lưu trên Supabase Storage (S3 API) qua presigned URL.

## Chạy backend

```bash
cp .env.example .env      # điền DATABASE_URL, JWT_SECRET, JWT_REFRESH_SECRET, S3_*
npx prisma generate
npx prisma db push        # áp schema lên PostgreSQL (>= 15)
npm run build
npm start                 # http://0.0.0.0:3000
```

## Chạy app mobile

```bash
cd mobile
flutter pub get
flutter run --dart-define=API_BASE_URL=https://<service>.onrender.com
```

Không truyền `API_BASE_URL` thì app gọi `http://127.0.0.1:3000` (máy thật cần `adb reverse tcp:3000 tcp:3000`).

## Bảo mật

- Access token 15 phút, refresh token 7 ngày, hai secret riêng.
- `login`/`register` giới hạn 10 request/phút/IP, các route auth khác 60/phút.
- CORS mặc định đóng; khai báo `CORS_ORIGINS` nếu cần gọi từ web.
