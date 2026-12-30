# MedAI · App Đặt Lịch Khám · Nhóm 13

Đồ án Chuyên ngành 2 — Hệ thống đặt lịch khám và quản lý khám cho 3 vai trò **Bệnh nhân / Bác sĩ / Quản trị viên** (chỉ dùng dữ liệu demo cục bộ, không gọi AI bên ngoài).

- **Stack:** Flutter (Web / Android) · NestJS (TypeScript) · PostgreSQL 18 · Nginx / Docker Compose.

## Cấu trúc dự án

- `backend/`: API NestJS, TypeORM, migrations, test Jest.
- `frontend/`: Ứng dụng Flutter (`lib/`, `android/`, `web/`, `test/`).
- `ops/docker/`: Cấu hình Docker Compose, Nginx và các script chạy demo.

## Yêu cầu môi trường

- **Chạy từ mã nguồn:** Node.js `24`, PostgreSQL `18`, Flutter (Dart `>=3.10.7`), Android SDK/JDK (nếu build APK).
- **Chạy trọn gói bằng Docker:** Windows 11 + Docker Desktop (Linux containers).
- **Tùy chọn:** `adb` (máy ảo / USB Android), `cloudflared` (HTTPS Tunnel cho iOS/Android ngoài Wi-Fi).

---

## 1. Cấu hình & chạy Backend (`backend/`)

> Nếu đã chạy sẵn Backend bằng Docker R4 (cổng `3396`) hoặc nối vào link LAN/Tunnel của thành viên khác thì bỏ qua bước này và chạy thẳng **Bước 2 (Frontend)**.

1. Tạo một database PostgreSQL 18 trống mới (tên chỉ gồm `[a-z0-9_]`, không dùng `postgres`, `dacn_db`, `template0`, `template1`).
2. Sao chép `backend/.env.example` → `backend/.env` và điền:
   - `DB_HOST`, `DB_PORT`, `DB_USERNAME`, `DB_PASSWORD`, `DB_NAME`
   - `JWT_SECRET` (chuỗi bí mật ngẫu nhiên)
   - `STORAGE_ROOT` (đường dẫn tuyệt đối ngoài mã nguồn)
   - `API_HOST` (mặc định `127.0.0.1`), `API_PORT` (mặc định `3000`; Docker map `3396`)
   - `AI_TEXT_EXTERNAL_ENABLED=0`
3. Cài gói, chạy migration và khởi động:

```powershell
cd backend
npm ci
npm run typeorm -- migration:run
npm run start:dev
```

---

## 2. Cấu hình & chạy Frontend (`frontend/`)

```powershell
cd frontend
flutter pub get
```

Các cờ `--dart-define` chính:
- `API_BASE_URL`: URL Backend trực tiếp (local `http://127.0.0.1:3000`, Docker `http://127.0.0.1:3396`).
- `SAME_ORIGIN_API=true`: Web tự gọi `/api` cùng origin (khi chạy qua Nginx Docker).
- `MEDAI_CHAT_V3=true` và `MEDAI_CHAT_55=true`: bật luồng chat & gửi ảnh da liễu.

---

## 3. Cấu hình chạy thử trên 3 nền tảng

### Web (Desktop)
- **Local dev:**
  ```powershell
  cd frontend
  flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:3000 --dart-define=MEDAI_CHAT_V3=true --dart-define=MEDAI_CHAT_55=true
  ```
- **Build release (cho Nginx):**
  ```powershell
  cd frontend
  flutter build web --no-pub --release --no-web-resources-cdn --pwa-strategy=none --dart-define=SAME_ORIGIN_API=true --dart-define=MEDAI_CHAT_V3=true --dart-define=MEDAI_CHAT_55=true
  ```
- **Qua Docker:** mở `http://127.0.0.1:8136/` (màn chọn đủ 3 vai trò).

### Android (Máy ảo & Máy thật)
- **Máy ảo / USB:**
  ```powershell
  adb reverse tcp:3000 tcp:3000   # đổi 3000 -> 3396 nếu chạy Docker
  cd frontend
  flutter run -d <device_id> --dart-define=API_BASE_URL=http://127.0.0.1:3000 --dart-define=MEDAI_CHAT_V3=true --dart-define=MEDAI_CHAT_55=true
  ```
  Build APK debug R4: `flutter build apk --debug --no-pub --dart-define=API_BASE_URL=http://127.0.0.1:3396 --dart-define=MEDAI_CHAT_V3=true --dart-define=MEDAI_CHAT_55=true`
- **Máy thật qua Wi-Fi LAN:** chạy `ops/docker/START_LAN.cmd` (mở Windows Firewall TCP `8136`, `3396`) — script tự in **mã QR** và lưu `.runtime/qr_lan.png` để quét trực tiếp vào FE.
  - Trình duyệt Chrome: mở `http://<IP_LAN>:8136/`.
  - App APK: vào **Cấu hình máy chủ** ở màn Chọn vai trò → nhập `http://<IP_LAN>:3396` → **Kiểm tra kết nối** → **Lưu**.

### iOS (Máy thật qua Safari)
Repo chưa có thư mục native `frontend/ios/`, nên trên iOS chạy trực tiếp cổng Web 3 vai trò bằng Safari:
- **Khuyên dùng (HTTPS Tunnel):** chạy `ops/docker/START_LAN.cmd -Tunnel` (Cloudflare) hoặc `ops/docker/START_LAN.cmd -SshTunnel` (dự phòng `localhost.run` qua SSH nếu Cloudflare lỗi DNS) — script tự in **mã QR** và lưu `.runtime/qr_tunnel.png`.
- **Cùng Wi-Fi (LAN):** chạy `ops/docker/START_LAN.cmd`, quét mã QR hoặc mở `http://<IP_LAN>:8136/` trên Safari.

---

## 4. Chạy nhanh trọn bộ bằng Docker (Demo R4)

Giải nén bộ cài `MedAI-Nhom13-Docker-r4.zip` ra thư mục mới (không chạy `SETUP.cmd` trực tiếp trong repo Git):

1. `SETUP.cmd` — cài đặt lần đầu, sinh tài khoản demo tại `TAI_KHOAN_DEMO.txt`.
2. `START.cmd` (loopback), `START_LAN.cmd` (LAN + QR), `START_LAN.cmd -Tunnel` (Cloudflare + QR), hoặc `START_LAN.cmd -SshTunnel` (SSH `localhost.run` + QR).
3. `CHECK.cmd` — kiểm tra dịch vụ (Web `http://127.0.0.1:8136/`, API `http://127.0.0.1:3396/`).
4. `STOP.cmd` — dừng container (giữ nguyên volume dữ liệu).

---

## 5. Kiểm tra nhanh

```powershell
# Backend
cd backend
npm run lint:check
npm test
npm run build

# Frontend
cd frontend
flutter analyze --no-pub
flutter test --no-pub --concurrency=2
```
