# Đồng bộ phần lõi với Farmer-Mobile

Thư mục `lib/core/` được **chép** từ Farmer-Mobile (cùng bố cục), không làm package dùng chung. Mỗi file chép có dòng đầu:

```
// core copied from Farmer-Mobile@<sha>
```

`<sha>` là commit của Farmer-Mobile tại thời điểm chép. Hiện là `3eb1305`, một commit trên nhánh `feature/mobile-cleanup`, **chưa đẩy lên GitHub**. Khi nhánh Farmer-Mobile được merge, đối chiếu lại sha trên `main`.

## File chép nguyên văn (không sửa)
- `constants/app_colors.dart`, `constants/app_text_styles.dart`
- `theme/app_theme.dart`
- `network/app_exception.dart`, `auth_interceptor.dart`, `dio_provider.dart`, `paged.dart`, `paged_list.dart`, `problem_messages_vi.dart`
- `session/session_manager.dart`
- `storage/token_store.dart`
- `utils/formatters.dart`, `json_utils.dart`, `validators.dart`, `vn_time.dart`
- `widgets/error_retry_view.dart`, `status_badge.dart`, `coming_soon_view.dart`
- `labels/status_label.dart`

## File khác nhau giữa hai app (viết riêng)
- `config/app_identity.dart`: vai trò bắt buộc (`DELIVERY_STAFF`), tên app, câu báo sai vai trò.
- `config/env.dart`: bỏ cấu hình payOS (app này không thu tiền).

## Không chép
- `storage/app_prefs.dart` (cờ onboarding, không có ở app tài xế)
- `labels/order_labels.dart`, `labels/debt_labels.dart` (nhãn của nông dân; nhãn của tài xế viết riêng, lấy từ `Management-Webs/src/utils/deliveryLabels.ts`)

## Khi sửa phần lõi
1. Sửa ở một app, chạy test của app đó.
2. Chép file sang app kia, cập nhật sha ở dòng đầu, chạy test.
3. Các test của lõi (`test/core/**`, `test/support/fakes.dart`) cũng được chép; giữ chúng giống nhau.

Bài học đã rút ra ở Farmer-Mobile (đã nằm trong phần lõi): `SessionManager.updateUser` **không** thông báo cho router, vì router refresh khi đang có trang đẩy lên trên khung tab sẽ làm trang đó kẹt lại; tên mới đi qua `session.profileChanges` / `sessionUserProvider`.
