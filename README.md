# MedAI · Smart Healthcare System · Nhóm 13

Đồ án Chuyên ngành 2 — hệ thống đặt lịch khám bệnh, điều phối ca trực, quản lý phiên bản phiếu khám PDF và trợ lý AI da liễu mô phỏng cục bộ (phiên bản thực hành **R4**).

> **Lưu ý:** Dự án chỉ sử dụng dữ liệu hư cấu trong môi trường cục bộ (`AI_TEXT_EXTERNAL_ENABLED=0`, `AI_TEXT_SUMMARY_MODE=mock`). Không dùng để chẩn đoán y tế thật hoặc lưu trữ bệnh án thật.

---

## Tính năng chính theo 3 vai trò

| Vai trò | Chức năng nổi bật |
| :--- | :--- |
| **Bệnh nhân** | Đặt lịch theo ca/khung giờ, đính kèm ảnh tùy chọn; chat AI da liễu & gửi ảnh (**JPG/PNG/WebP**, chuẩn hóa Canvas 2D trên Web); duyệt tóm tắt chỉ đọc; tự đồng bộ trạng thái lịch mỗi **8 giây**; xem **Thông báo** phân loại màu (`Đã chấp nhận`, `Bác sĩ từ chối`, `Bác sĩ đã hủy`, ô **`Lý do:`**, nhãn **`Mới`**) kèm SnackBar & Banner thời gian thực; xem kết quả khám, phiếu PDF theo phiên bản (`V1`, `V2`) và lịch tái khám. |
| **Bác sĩ** | Đăng ký ca trực; xác nhận / từ chối lịch; **hủy trực tiếp lịch Đã xác nhận (chưa tiếp nhận)** kèm lý do bắt buộc (chuyển trạng thái `-2`, gửi thông báo ngay cho Bệnh nhân và đồng bộ sang Admin); tiếp nhận, khám, lưu nháp, bàn giao ca, đính chính kết quả bằng phiên bản mới; xem **Thông báo nội bộ** (`StaffBell`). |
| **Quản trị viên (Admin)** | Quản lý hồ sơ bác sĩ & chứng chỉ hành nghề; duyệt ca nghỉ và điều phối lịch hẹn; tra cứu lịch hẹn và lý do hủy (quyền mở nội dung khám & PDF được kiểm tra tại máy chủ). |

---

## Kiến trúc & Cấu trúc thư mục

### Công nghệ sử dụng

- **Frontend:** Flutter / Dart (`sdk: ^3.10.7`), hỗ trợ Web và Android (iOS chạy qua Safari trên cổng Web).
- **Backend:** NestJS 11, TypeScript 5.7, TypeORM 0.3, `sharp`, `pdfkit`, Swagger (tùy chọn).
- **Cơ sở dữ liệu:** PostgreSQL 18 (`synchronize: false`, `migrationsRun: false`, kiểm tra schema qua `verifySchema()` khi khởi động).
- **Proxy / Triển khai:** Nginx reverse proxy (`/api/` → `api:3000`), Docker Compose.

### Sơ đồ cổng dịch vụ

| Dịch vụ | Cổng nội bộ | Cổng Docker trên máy host | Ghi chú |
| :--- | :---: | :---: | :--- |
| PostgreSQL (`db`) | `5432` | *Không mở ra ngoài* | Chỉ giao tiếp nội bộ trong mạng Compose |
| Backend API (`api`) | `3000` | `3396` → `3000` | Local dev chạy trực tiếp `http://127.0.0.1:3000` |
| Web / Nginx (`web`) | `80` | `8136` → `80` | Cổng Web đủ 3 vai trò, proxy `/api/` sang `api:3000` |

> Mặc định Docker bind về `127.0.0.1` (`MEDAI_BIND_HOST=127.0.0.1`). Khi chạy cho điện thoại thật cùng Wi-Fi, đặt `MEDAI_BIND_HOST=0.0.0.0` (hoặc chạy `ops/docker/START_LAN.cmd`).

### Cấu trúc thư mục

```text
AppDatLichKham/
├── backend/       # API NestJS, TypeORM entities, baseline/migrations, kiểm thử Jest
├── frontend/      # Ứng dụng Flutter (lib/, android/, web/, test/, assets/)
├── ops/docker/    # compose.yaml, Dockerfile, nginx.conf, scripts SETUP/START/START_LAN/CHECK/STOP
├── ai/            # Script Python nghiên cứu / mô phỏng demo da liễu cục bộ
└── docs/          # Tài liệu hướng dẫn offline (HTML)
```

---

## Yêu cầu môi trường

- **Nếu chạy bằng Docker (Demo trọn gói R4):**
  - Windows 11 + Docker Desktop (chế độ Linux containers).
  - Tùy chọn: `cloudflared` (mở HTTPS Tunnel cho iOS/Android ngoài Wi-Fi), LDPlayer 9 hoặc Android Emulator + `adb` (nếu test APK).
- **Nếu chạy phát triển từ mã nguồn:**
  - Node.js **24** & `npm`.
  - PostgreSQL **18**.
  - Flutter (Dart `>=3.10.7`), Android SDK **36** và JDK tương thích Gradle wrapper (khi build APK Android).

---

## Cách 1 — Chạy nhanh bằng Docker (Demo trọn gói R4)

Bộ cài ngoại tuyến **MedAI-Nhom13-Docker-r4.zip** và tệp `.sha256` được phân phối riêng (repo Git không chứa image, APK, archive, tài khoản hay database đã chạy).

> **Lưu ý:** Không chạy `SETUP.cmd` trực tiếp trong cây mã nguồn Git vì bộ cài cần đầy đủ image, manifest, tài nguyên mẫu, APK và SQL ngoại tuyến.

1. Đối chiếu SHA-256 của `MedAI-Nhom13-Docker-r4.zip`, giải nén vào một thư mục NTFS mới trên Windows 11.
2. Mở Docker Desktop (chế độ Linux containers).
3. Trong thư mục bộ cài vừa giải nén, dùng các script điều khiển:
   - `SETUP.cmd`: chạy **1 lần đầu** để tạo DB, khởi tạo schema 5 mốc và seed dữ liệu mẫu. Sinh tệp `TAI_KHOAN_DEMO.txt` chứa tài khoản demo (không commit lên Git).
   - `START.cmd`: khởi động ở chế độ loopback (`http://127.0.0.1:8136/` và `http://127.0.0.1:3396`), phù hợp cho máy tính và máy ảo Android.
   - `START_LAN.cmd`: mở LAN (`MEDAI_BIND_HOST=0.0.0.0`) cho điện thoại thật cùng Wi-Fi.
   - `START_LAN.cmd -Tunnel`: chạy loopback kèm Cloudflare HTTPS Tunnel (khuyên dùng cho iOS Safari hoặc thiết bị khác Wi-Fi).
   - `CHECK.cmd`: kiểm tra trạng thái sức khỏe của `db`, `api`, `web`.
   - `STOP.cmd`: dừng các container (giữ nguyên volume dữ liệu).

---

## Cách 2 — Thiết lập & chạy thủ công từ mã nguồn

### 1. Backend (`backend/`)

1. **Tạo database PostgreSQL 18 mới:**
   - Tên DB chỉ gồm `[a-z0-9_]` và bắt đầu bằng chữ cái (ví dụ `medai_dev_local`).
   - Không dùng các tên bị chặn bởi `backend/src/database/database.config.ts`: `postgres`, `template0`, `template1`, `dacn_db`, `replace_with_explicit_database_name`.
2. **Cấu hình biến môi trường:**
   - Sao chép `backend/.env.example` thành `backend/.env` và điền các giá trị:

   | Biến | Bắt buộc | Mô tả |
   | :--- | :---: | :--- |
   | `DB_HOST` | Có | Host PostgreSQL (vd: `127.0.0.1`, hoặc `db` trong Compose) |
   | `DB_PORT` | Có | Cổng PostgreSQL (mặc định `5432`) |
   | `DB_USERNAME` | Có | Tên đăng nhập DB |
   | `DB_PASSWORD` | Có | Mật khẩu DB |
   | `DB_NAME` | Có | Tên DB riêng vừa tạo |
   | `JWT_SECRET` | Có | Chuỗi bí mật ngẫu nhiên ký JWT |
   | `STORAGE_ROOT` | Có | Đường dẫn tuyệt đối **ngoài mã nguồn** để lưu ảnh riêng và PDF |
   | `API_HOST` | Tùy chọn | Mặc định `127.0.0.1` (đặt `0.0.0.0` nếu cho máy LAN truy cập) |
   | `API_PORT` | Tùy chọn | Mặc định `3000` |
   | `PDF_FONT_REGULAR` / `PDF_FONT_BOLD` | Khi xuất PDF | Đường dẫn font Roboto Regular / Bold cho `pdfkit` |
   | `AI_TEXT_EXTERNAL_ENABLED` | Có | Giữ `0` (chỉ mô phỏng nội bộ, không gọi dịch vụ ngoài) |
   | `CORS_ORIGINS` | Tùy chọn | Danh sách origin cho phép (cách nhau bằng dấu phẩy) |
   | `TRUST_PROXY` | Tùy chọn | Cấu hình proxy tin cậy (vd: `loopback, uniquelocal` khi sau Nginx/Tunnel) |
   | `ENABLE_SWAGGER` | Tùy chọn | Đặt `true` để bật Swagger UI tại `/api` |

3. **Khởi tạo schema (5 mốc trong `medai_schema_history`):**
   - `synchronize` và `migrationsRun` luôn tắt để bảo vệ dữ liệu.
   - Chạy migration baseline trên DB mới:
     ```powershell
     cd backend
     npm ci
     npm run typeorm -- migration:run
     ```
     *(Hoặc import tệp SQL `medai_demo.sql` từ bộ cài R4 vào DB trống. Khi khởi động, `verifySchema()` sẽ đối chiếu đầy đủ bảng, cột và 5 mốc lịch sử.)*
4. **Chạy Backend:**
   ```powershell
   # Chế độ phát triển (watch)
   npm run start:dev

   # Hoặc build & chạy production
   npm run build
   npm run start:prod
   ```
   Kiểm tra nhanh tại `http://127.0.0.1:3000/hello` (trả về chuỗi chào `Hello World`).

### 2. Frontend (`frontend/`)

1. **Cài dependencies:**
   ```powershell
   cd frontend
   flutter pub get
   ```
2. **Các cờ `--dart-define` thường dùng:**
   - `API_BASE_URL`: URL Backend trực tiếp (mặc định `http://127.0.0.1:3000`, Docker dùng `http://127.0.0.1:3396`).
   - `SAME_ORIGIN_API=true`: bản Web tự gọi `/api` cùng origin (dùng khi phục vụ qua Nginx Docker).
   - `MEDAI_CHAT_V3=true`, `MEDAI_CHAT_55=true`: bật luồng chat & gửi ảnh da liễu.
   - `ADMIN_WEB_URL`: địa chỉ cổng Web (ví dụ `http://127.0.0.1:8136`).
3. **Cấu hình Android SDK:** tạo `frontend/android/local.properties` trỏ đến đường dẫn Android SDK trên máy bạn (không sao chép tệp của người khác).

---

## Cấu hình chạy thử trên 3 nền tảng

### 1. Web (Chrome / Edge trên máy tính)

- **Qua Docker (nhanh nhất):** mở `http://127.0.0.1:8136/`. Trang mở mặc định màn chọn đủ **3 vai trò (Bệnh nhân / Bác sĩ / Quản trị viên)**, lưu phiên bằng `sessionStorage` (tải lại F5 không mất đăng nhập) và tự đồng bộ lịch mỗi 8 giây.
- **Chạy dev từ mã nguồn:**
  ```powershell
  cd frontend
  flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:3000 --dart-define=MEDAI_CHAT_V3=true --dart-define=MEDAI_CHAT_55=true
  ```
- **Build Web release (để đóng gói cùng Nginx):**
  ```powershell
  cd frontend
  flutter build web --no-pub --release --no-web-resources-cdn --pwa-strategy=none --dart-define=SAME_ORIGIN_API=true --dart-define=MEDAI_CHAT_V3=true --dart-define=MEDAI_CHAT_55=true
  ```

### 2. Android (Máy ảo LDPlayer / Emulator & Máy thật)

- **Qua cáp USB / Máy ảo (Loopback):**
  1. Kiểm tra thiết bị đang kết nối: `adb devices`.
  2. Chuyển tiếp cổng từ thiết bị về máy tính:
     - Với Docker: `adb reverse tcp:3396 tcp:3396`
     - Với local dev: `adb reverse tcp:3000 tcp:3000`
  3. Chạy trực tiếp hoặc build APK debug:
     ```powershell
     cd frontend
     # Chạy trực tiếp (thay <device_id> và cổng 3000/3396 tương ứng)
     flutter run -d <device_id> --dart-define=MEDAI_CHAT_V3=true --dart-define=MEDAI_CHAT_55=true --dart-define=API_BASE_URL=http://127.0.0.1:3396 --dart-define=ADMIN_WEB_URL=http://127.0.0.1:8136

     # Hoặc build APK debug (bản R4)
     $env:MEDAI_VERIFY_APP='r4'
     flutter build apk --debug --no-pub --build-number=65 --build-name=1.0.0-minhr4 --dart-define=MEDAI_CHAT_V3=true --dart-define=MEDAI_CHAT_55=true --dart-define=API_BASE_URL=http://127.0.0.1:3396 --dart-define=ADMIN_WEB_URL=http://127.0.0.1:8136
     ```
- **Máy thật không cần cáp (Wi-Fi LAN hoặc HTTPS Tunnel):**
  - Chạy `ops/docker/START_LAN.cmd` (mở Windows Defender Firewall cho TCP `8136` và `3396`) hoặc `ops/docker/START_LAN.cmd -Tunnel`.
  - **Android Chrome:** mở `http://<IP_LAN>:8136/` (LAN) hoặc `https://<ten>.trycloudflare.com/` (Tunnel).
  - **APK Android:** chạm **Cấu hình máy chủ (LAN / Tunnel)** ngay dưới màn Chọn vai trò → nhập `http://<IP_LAN>:3396` (hoặc `http://<IP_LAN>:8136/api` / `https://<ten>.trycloudflare.com/api`) → bấm **Kiểm tra kết nối** → **Lưu**.

### 3. iOS (iPhone / iPad thật qua Safari)

> Repo hiện chưa khởi tạo thư mục native `frontend/ios/` (Xcode). Trên iOS, hệ thống chạy trực tiếp **cổng Web đủ 3 vai trò trên Safari** (có thể chọn *Chia sẻ → Thêm vào MH chính* để mở như ứng dụng).

- **Khuyên dùng — Cloudflare HTTPS Tunnel (ổn định trên iOS Safari và mạng khác Wi-Fi):**
  1. Cài `cloudflared` (nếu chưa có): `winget install Cloudflare.cloudflared`.
  2. Chạy `ops/docker/START_LAN.cmd -Tunnel` (hoặc `cloudflared tunnel --url http://127.0.0.1:8136`).
  3. Mở đường dẫn `https://<ten>.trycloudflare.com/` trên Safari.
- **Mạng LAN (cùng Wi-Fi):**
  1. Chạy `ops/docker/START_LAN.cmd` và mở Windows Firewall cho TCP `8136` và `3396`.
  2. Mở `http://<IP_LAN>:8136/` trên Safari.

---

## Kiểm tra mã nguồn (Lint, Build & Test)

Không chạy test tích hợp trên cơ sở dữ liệu đang sử dụng.

**Backend (`backend/`):**

```powershell
npm ci
npm run lint:check
node node_modules/typescript/bin/tsc -p tsconfig.build.json --noEmit --incremental false
node node_modules/jest/bin/jest.js --runInBand --no-cache --watch=false
npm run build
```

**Frontend (`frontend/`):**

```powershell
flutter pub get
flutter analyze --no-pub
flutter test --no-pub --concurrency=2
```

---

## Tài liệu offline đi kèm

- [Hướng dẫn Docker](docs/MedAI_Huong_dan_Docker.html)
- [Sổ tay Bác sĩ & Quản trị](docs/MedAI_So_tay_Minh.html)

*(Mở trực tiếp bằng Chrome; hai tài liệu hoạt động offline.)*

---

## Lưu ý bảo mật & Git

- Không commit `.env`, `TAI_KHOAN_DEMO.txt`, khóa bí mật (`*.key`, `*.pem`, `*.jks`, `*.keystore`), dữ liệu cá nhân thật, hoặc các tệp đóng gói (`.apk`, `.zip`, `.tar`, `.pdf`, `.pt`).
- Không chạy `seed` lên database đang có dữ liệu thật.
- Xem `ops/docker/compose.yaml`, `ops/docker/nginx.conf`, `ops/docker/Dockerfile` và `ops/docker/Web.Dockerfile` để đối chiếu cấu hình triển khai.
