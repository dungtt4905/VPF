// Import đầu tiên của main.ts: nạp .env trước khi module nào khác chạy. Trên Railway không có file .env
// (biến đặt trong dashboard) nên thiếu file là bình thường; chỉ bỏ qua lỗi "không tồn tại", lỗi khác (file hỏng) thì báo.
import { loadEnvIfPresent } from "./env";

loadEnvIfPresent();
