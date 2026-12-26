# Account V2 — thử nghiệm Google và yêu cầu tham gia nhiều trường

Bản Account V2 giữ Firebase Auth làm danh tính (một UID cho một người), không
tạo hồ sơ trường khi đăng ký. Tài khoản email xác minh email; Google dùng
Firebase Auth OAuth. Không tự ghép hai UID theo chuỗi email hoặc cấp quyền
giảng viên dựa vào UI.

## 1. Kiểm thử code bình thường

`flutter pub get`, `flutter test`, `flutter run -d chrome`.
Bản mặc định giữ chế độ cũ, bao gồm trang đăng nhập email trước đây; email
liên hệ mới có hiệu lực không cần bật thử nghiệm.

## 2. Chuẩn bị Firebase DEV riêng (không phải project có dữ liệu thật)

1. Tạo một Firebase project phát triển, ví dụ qr-attendly-dev. Chọn project
   DEV khi cấu hình FlutterFire CLI (`flutterfire configure --project=<DEV_PROJECT_ID>`);
   giữ bản sao cấu hình cũ ở nơi riêng, không commit thông tin cấu hình
   cục bộ hoặc service-account vào GitHub.
2. Authentication → Sign-in method: bật Email/Password và Google.
   Chọn email hỗ trợ duchieungopt@gmail.com nếu Firebase cho phép chọn tài khoản đó.
   Với Web, kiểm tra Authorized domains, thêm localhost khi thiếu.
3. Android: đăng ký đúng Application ID, thêm SHA-1/SHA-256 của debug key
   (`cd android; .\gradlew signingReport` trong PowerShell), tải cấu hình
   Firebase DEV mới vào android/app/google-services.json và cập nhật FlutterFire.
   iOS cần cấu hình OAuth/URL scheme theo project thật trước khi thử; chưa
   kiểm tra thiết bị iOS trong mốc này.
4. Tạo trường thử nghiệm theo [school-catalog-setup.md](school-catalog-setup.md).
   Thêm profile cũ bằng dữ liệu giả lập nếu cần so sánh luồng dashboard.
5. Chạy bộ kiểm thử Security Rules bên dưới. **Chỉ khi kiểm thử đạt** thì
   chép rules mới từ `firestore.rules` vào Firestore Rules của project DEV
   và Publish. Không publish lên production. Rules mới cố ý chặn tạo trực
   tiếp documents students/lectures từ client (legacy signup sẽ không hoạt
   động với rules DEV mới); existing profiles không bị xóa. Backend đáng
   tin cậy sẽ cấp quyền ở bước tiếp theo.
6. Chạy phiên bản thử nghiệm:
   ```powershell
   flutter run -d chrome --dart-define=QR_ACCOUNT_V2=true
   ```
   Flag chỉ bật UI thử nghiệm, không phải cơ chế bảo mật. OAuth Google chỉ
   hiển thị trên Chrome/Web, Android, iOS. Không bật provider mới ở project
   production khi rules và migration đa trường chưa hoàn tất.

## 3. Kịch bản kiểm thử chức năng

- Tạo tài khoản bằng email/mật khẩu, chưa chọn trường. Sau đăng ký chọn gửi
  email xác minh, mở link trong email rồi bấm Tải lại trạng thái.
- Chọn một trường đã cấu hình và vai trò SV/GV, gửi yêu cầu; trạng thái
  Chờ xét duyệt. Có thể gửi yêu cầu khác cho trường thứ hai.
- Gửi trùng cùng trường/vai trò phải bị từ chối.
- Google: dùng một tài khoản test riêng, thử hủy popup và đăng nhập thành
  công. Tài khoản Google mới chỉ có danh tính, không có quyền quản lý trường.
- Tài khoản cũ có đúng một hồ sơ server cho phép mở dashboard cũ sau khi
  chọn trường. Trường hợp hai hồ sơ cũ/override lệch trường bị từ chối.
- Sau khi chọn dashboard cũ, Cài đặt → Trường của bạn quay về danh sách.
- Tải lại trình duyệt: tài khoản vẫn có identity; không tin role/schoolId lưu
  cục bộ để tự kích hoạt dashboard.
- Google không ghi mật khẩu, token OAuth hay thông tin Google Contacts.
  Khi có lỗi một email nhiều provider, dùng phương thức gốc; liên kết
  provider có xác thực lại sẽ được bổ sung sau.

## 4. Kiểm thử Security Rules độc lập

Cài Node.js (20+), Java phù hợp Firebase Emulator, sau đó chạy ở thư mục gốc:
```powershell
npm --prefix tools/firestore-rules-tests install
npm --prefix tools/firestore-rules-tests test
```
Lệnh chỉ dùng `demo-qr-attendly` trên Firestore Emulator cục bộ, không kết nối
production. Firebase CLI có thể tải emulator trong lần chạy đầu. Không
deploy rules bằng lệnh kiểm thử này.

## 5. Mô hình lưu trữ và mốc tiếp theo

- Firebase Auth: danh tính email/Google.
- `users/{uid}/membership_requests/{role}__{schoolId}`: yêu cầu pending,
  gồm schoolId, requestedRole, status, createdAt; người gửi chỉ đọc của mình.
- `users/{uid}/memberships/{membershipId}`: dành cho quyền do backend cấp,
  client không được viết. Chưa mở dashboard từ collection này.
- Duyệt yêu cầu, tạo trial workspace, định danh lớp/trường, active memberships,
  chọn nhiều trường/vai trò, REST API (Dio + Cloud Functions) và cách ly
  dữ liệu liên trường là phần tiếp theo. Yêu cầu được duyệt không tự mở
  dashboard cũ.
- Rules là bản dev chuyển tiếp: vẫn còn public profile reads phục vụ legacy
  ID login và các collection cũ chưa cô lập toàn bộ theo schoolId. Không
  công khai hoặc dùng dữ liệu thật. Cần migrate, kiểm thử và siết rules ở
  giai đoạn backend-security trước khi phát hành.

Tham khảo cấu hình Google: https://firebase.google.com/docs/auth/flutter/federated-auth
