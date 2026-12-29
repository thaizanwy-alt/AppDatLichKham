# MedAI · Smart Healthcare System · Nhóm 13

Đồ án chuyên ngành 2. Phiên bản thực hành R4 dựa trên Demo 64, APK Android debug 65. Chỉ sử dụng dữ liệu hư cấu trong môi trường cục bộ. Không dùng để chẩn đoán hoặc lưu bệnh án thật.

## Minh chạy thử

Bộ cài riêng **MedAI-Nhom13-Docker-r4.zip** và tệp kiểm SHA256 đi cùng được chuyển trực tiếp. Bản mã nguồn không chứa archive, image, APK, tài khoản hay database đã chạy.

1. Đối chiếu SHA256, giải nén vào một thư mục NTFS mới trên Windows 11. Khởi động Docker Desktop ở chế độ Linux, một LDPlayer 9 online và ADB trong PATH hoặc Android SDK.
2. Chạy SETUP.cmd một lần rồi START.cmd. Kiểm bằng CHECK.cmd. Khi nghỉ dùng STOP.cmd trong cùng thư mục. Không xóa volume.
3. Xem TAI_KHOAN_DEMO.txt sinh tại lần cài đầu. BN1 mở lịch #6 trên Android, BS1 tìm cùng lịch trong tab Lịch hẹn. AD1 tra mã 6 tại http://127.0.0.1:8136/. Xem phiếu #1 V1 và V2 với BN1. BS2 không có quyền tải.
4. Xem [Hướng dẫn Docker](docs/MedAI_Huong_dan_Docker.html) và [Sổ tay bác sĩ, quản trị](docs/MedAI_So_tay_Minh.html) bằng Chrome. Hai tài liệu hoạt động offline. Dòng SQL trỏ vào tệp SQL của bộ cài riêng.

## Luồng và giới hạn

- Bệnh nhân chọn giờ, gửi ảnh tùy chọn, duyệt tóm tắt chỉ đọc, theo dõi trạng thái, nhận thông báo, xem kết quả và tái khám.
- Bác sĩ đăng ký ca, xử lý lịch, tiếp nhận, khám, lưu nháp, bàn giao và đính chính bằng phiên bản mới. Quyền mở tệp được kiểm ở máy chủ.
- Admin quản lý hồ sơ, ca nghỉ, điều phối và tra lịch. Nội dung khám chỉ dành cho người có quyền.
- Flutter/Dart trong frontend, NestJS/TypeScript và TypeORM trong backend, PostgreSQL 18, Nginx cho Web. API loopback 3396, proxy Web /api/, không công bố cổng PostgreSQL.
- Mô phỏng nội bộ cho văn bản, không có dịch vụ bên ngoài. app_activation_allowed=false. Worker nghiên cứu phụ thuộc tài nguyên riêng. Không có trọng số, dữ liệu nghiên cứu hay suy luận chẩn đoán bệnh nhân ở bản này.

## Kiểm tra mã nguồn

Từ thư mục backend, dùng Node 24, npm và lockfile có sẵn. Trên Windows đặt thư mục tạm, cache npm và Flutter trên ổ còn đủ dung lượng. Không chạy test tích hợp trên DB hiện có.

```powershell
npm ci
node node_modules/typescript/bin/tsc -p tsconfig.build.json --noEmit --incremental false
node node_modules/jest/bin/jest.js --runInBand --no-cache --watch=false
npm run build
```

Từ frontend, dùng Flutter với Dart >=3.10.7, SDK Android 36 và JDK tương thích Gradle wrapper. Flutter tạo launcher Gradle từ SDK nếu thiếu. Tạo android/local.properties theo SDK trên máy, không sao chép đường dẫn của người khác.

```powershell
flutter pub get
flutter analyze --no-pub
flutter test --no-pub --concurrency=2
$env:MEDAI_VERIFY_APP='r4'
flutter build apk --debug --no-pub --build-number=65 --build-name=1.0.0-minhr4 --dart-define=MEDAI_CHAT_V3=true --dart-define=MEDAI_CHAT_55=true --dart-define=API_BASE_URL=http://127.0.0.1:3396 --dart-define=ADMIN_WEB_URL=http://127.0.0.1:8136
flutter build web --no-pub --release --no-web-resources-cdn --pwa-strategy=none --dart-define=SAME_ORIGIN_API=true --dart-define=MEDAI_CHAT_V3=true --dart-define=MEDAI_CHAT_55=true
```

## Cấu hình cục bộ

ops/docker lưu launcher, Compose, hai Dockerfile và mã khởi tạo để đối chiếu. Không chạy SETUP ngay trong cây Git. Nó cần bộ ngoại tuyến đã kiểm gồm ba image, manifest, tài nguyên mẫu, APK và SQL. Bộ cài không cần môi trường lập trình. Dockerfile API của máy đóng gói dùng tầng dependency Linux có sẵn với cùng lockfile. Có thể dựng tầng tương đương bằng npm ci --omit=dev trong /srv/medai trên Node 24 Linux. Chỉ đưa dist, package*.json, fonts, avatars tổng hợp và seed.cjs, check.cjs vào ngữ cảnh build API. Web dùng thư mục web đã biên dịch và nginx.conf.

backend/.env.example chỉ mô tả trường cấu hình. Cần tên DB riêng, DB_HOST, DB_PORT, DB_USERNAME, DB_PASSWORD, JWT_SECRET ngẫu nhiên, STORAGE_ROOT tuyệt đối ngoài mã nguồn và font PDF. Không đưa khóa, dữ liệu cá nhân hoặc tệp của bản cài vào Git. Giữ synchronize và migrationsRun tắt. Migration lịch sử có phạm vi riêng, không tự chạy hàng loạt. SETUP chỉ khởi tạo schema trên volume mới rồi gọi seed bằng API riêng trong mạng Compose. Không chạy seed trên dữ liệu đang sử dụng.
