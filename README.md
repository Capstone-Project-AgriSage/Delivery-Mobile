# AgriSage Giao hàng — ứng dụng cho tài xế

Ứng dụng Flutter (chỉ Android) để tài xế nhận phiếu giao, giao hàng, chụp ảnh bằng chứng và báo sự cố, dùng chung backend AgriSage với các web app.

## Công cụ
- Flutter 3.44 (Dart 3.12).
- JDK 21 cho Gradle (`flutter config --jdk-dir "<đường dẫn JDK 21>"`), vì AGP 9 / Gradle 9 cần JDK từ 17 trở lên.
- Android SDK có `platform-tools`; máy ảo Pixel 7 (API 35 trở lên) để thử.

## Chạy app
1. Chạy API (profile **http**, cổng 5206): `dotnet run --project src/AgriSage.Api --launch-profile http`.
   Không dùng profile https: nó chuyển hướng 307 sang cổng có chứng chỉ không tin cậy.
2. `flutter pub get`
3. `flutter run --dart-define-from-file=env/emulator.json`
   - Máy ảo gọi API qua `http://10.0.2.2:5206`.
   - Điện thoại cắm USB: tạo `env/device.json` (không đưa vào git) với `API_BASE_URL` là `http://localhost:5206` và chạy `adb reverse tcp:5206 tcp:5206`.

## Kiểm tra trước khi gửi PR
```
flutter analyze        # phải "No issues found"
flutter test
flutter build apk --debug --dart-define-from-file=env/emulator.json
```

## Lưu ý khi build trên Windows
`android/gradle.properties` đặt `kotlin.incremental=false`: khi dự án nằm ổ D còn mã plugin trong pub cache nằm ổ C, bộ nhớ đệm tăng dần của Kotlin báo lỗi "different roots" và build thất bại.

## Cấu trúc
```
lib/
├── core/        # chép từ Farmer-Mobile, xem CORE_SYNC.md
├── features/    # auth, overview, deliveries (danh sách, chi tiết, hoàn tất lần giao, sự cố), account
├── router/      # GoRouter + chặn truy cập khi chưa đăng nhập
└── shared/      # Khung 3 tab (app_shell)
env/             # Cấu hình theo môi trường (--dart-define-from-file)
```

## Quy ước
- Chỉ tài khoản có vai trò `DELIVERY_STAFF` đăng nhập được; tài khoản khác bị từ chối ngay cả khi đúng mật khẩu.
- Không có đăng ký và quên mật khẩu: tài khoản do cửa hàng cấp.
- Không commit bí mật (khóa, mật khẩu, token). `env/device.json` nằm ngoài git.
- Dữ liệu thử ghi vào DB dùng chung phải có tiền tố `TEST-`.
- Hợp đồng API nằm ở `Backend-Agrisage/docs/reference/api-flows/` (FLOW_2: giao hàng).
- Biểu tượng Android vẽ từ `assets/images/logo.svg`: `flutter test tool/make_launcher_icons.dart`.
