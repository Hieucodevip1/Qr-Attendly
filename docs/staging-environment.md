# Staging kín — QR Attendly

Android Staging qua Internet và bộ dữ liệu ẩn danh mở rộng: xem [Android Staging QA](android-staging-qa.md). Không dùng bộ K46 riêng trên cloud.

## Phạm vi
- Nhánh `feature/staging-environment`, tích hợp vào `dev` khi CI xanh. Không triển khai từ `main`, không thay đổi `firebase.json` production.
- Môi trường Web riêng, Firebase Auth/Firestore/Hosting/Functions riêng. Project ID bắt buộc dạng `qr-attendly-stg-<4–14 ký tự chữ thường hoặc số>`; ví dụ minh họa `qr-attendly-stg-ci01` **không phải project đã tạo**.
- Strict Account V2, API `qrStageApi` tại asia-southeast1, tối đa 2 instances. Chỉ cấp truy cập cho tài khoản giả lập được mời (UID `stg-...`, email `@example.test` đã xác minh, custom claim `qr_staging_tester: true`). API cũng kiểm tra token bị thu hồi và project; Firestore áp rule strict có thêm lớp kiểm tra tester. Hosting công khai chỉ chứa mã ứng dụng, không chứa dữ liệu riêng.
- Không có FCM/scheduled workers, đồng bộ API trường, xóa tài khoản tự động, mã đăng nhập demo trường, Google/phone/recovery email trên màn đăng nhập. Firebase web messaging service worker bị vô hiệu hóa chỉ trong bản build staging. Chức năng inbox và các API nghiệp vụ vẫn có thể kiểm thử. Không dùng thông tin sinh viên/giảng viên thật hoặc lịch cá nhân đã nhập demo local.
- Chưa chứng nhận khả năng tải trên cloud, chưa kiểm thử Android/iOS trên cloud thật, QR camera trên thiết bị thật, FCM, SMS hoặc tích hợp trường thực tế.

## Chuẩn bị thủ công (người quản trị Firebase)
1. Tạo **project mới, trống**, theo mẫu trên. Không chọn project `qr-attendly`. Chọn region Firestore sau khi xem xét yêu cầu lưu trú dữ liệu; API chạy Singapore. Không bật Google/Phone/OIDC hay email gửi thật. Bật Email/Password và tạo Web app của project staging nếu triển khai Web; tạo Firestore default database. Không ghi dữ liệu thật.
2. Chỉ bật Cloud Functions/Hosting và billing nếu chủ project đồng ý; nếu yêu cầu Blaze, kiểm tra giá/giới hạn và thiết lập budget alerts/quota trước. Budget alert không tự động giới hạn chi phí. Không cấp quyền ghi production cho identity triển khai staging. Không đặt khóa dịch vụ production trong checkout hay biến môi trường. Dùng IAM tối thiểu, ADC đăng nhập tại máy operator; không gửi credential/mật khẩu qua chat hoặc Git.
3. Clone checkout sạch từ `dev` sau khi CI qua, Node 22, Firebase CLI 14.27.0, Flutter 3.47.0. Dùng Linux/WSL. Chạy `flutter pub get --enforce-lockfile` và `npm --prefix functions ci`. Không có `lib/firebase_options.dart` trong checkout staging; công cụ chỉ tạo placeholder tạm. Không chạy lệnh build đồng thời cùng checkout.
4. Đặt biến project và web app ID thực tế (Web app ID lấy từ Project settings):
   ```sh
   export STAGE_ID='qr-attendly-stg-xxxx'
   export STAGE_APP='1:123456789012:web:abcdef0123456789'
   node tools/staging.cjs plan --project "$STAGE_ID"
   ```
   Plan không ghi cloud. Các lệnh sau được chạy **chỉ khi người quản trị xác nhận project**. Đăng nhập Firebase CLI bằng `firebase login` tại máy operator và kiểm tra project được chọn trong Console.
5. Chuẩn bị bundle (đọc SDK config thật qua Firebase CLI, build Web, tạo rules strict staging trong thư mục build riêng, không deploy):
   ```sh
   node tools/staging.cjs prepare --project "$STAGE_ID" --confirm-project "$STAGE_ID" --web-app "$STAGE_APP"
   ```
   Kiểm tra bundle: `functions/package.json` dùng staging-index.cjs, chỉ export qrStageApi, config site đúng staging, worker vô hiệu hóa, không có dữ liệu demo hoặc cấu hình production. Nếu SDK config khác định dạng dự kiến, công cụ dừng. Tuyệt đối không sửa điều kiện kiểm tra để tiếp tục bằng thông tin production.
6. Triển khai có xác nhận (tạo bundle mới rồi triển khai đúng functions codebase, rules/indexes, hosting; không dùng --force):
   ```sh
   node tools/staging.cjs deploy --project "$STAGE_ID" --confirm-project "$STAGE_ID" --web-app "$STAGE_APP" --execute yes
   ```
   Mọi cloud action bị từ chối nếu project sai. Runtime kiểm tra project môi trường. Lệnh smoke chạy sau deploy, kiểm tra health nhận đúng project và `/v1/me` không token trả 401. Nếu deploy lỗi, kiểm tra Console staging trước khi thử lại.
7. Tạo 36 tài khoản synthetic lần đầu (bao gồm student, lecturer, outsider, school representative, platform admin và lịch học 22 tuần) **chỉ khi staging hoàn toàn trống**. Dùng ADC có quyền đúng project; thiết lập cả hai biến môi trường để xác nhận:
   ```sh
   export QR_STAGING_PROJECT_ID="$STAGE_ID"
   export GOOGLE_CLOUD_PROJECT="$STAGE_ID"
   node functions/scripts/seed-staging.cjs --project "$STAGE_ID" --confirm-project "$STAGE_ID" --execute yes
   ```
   Tạo mật khẩu riêng bằng CSPRNG, không in mật khẩu ra console; lưu file `build/<project>-test-accounts.json` quyền 0600, được Git bỏ qua. Chỉ chia sẻ kênh an toàn. Nếu seed thất bại một phần, dừng; không tự xóa/ghi đè tài khoản hay dữ liệu, kiểm tra project staging thủ công.
8. Smoke lặp lại bất kỳ lúc nào:
   ```sh
   node tools/staging.cjs smoke --project "$STAGE_ID" --confirm-project "$STAGE_ID"
   ```
   Mở staging Hosting trong trình duyệt riêng với tester. Kiểm tra đăng nhập, đổi mật khẩu, 4 vai trò, lịch, điểm danh, báo nghỉ/học bù, thông báo inbox, cách ly trường, quyền camera. Fixture có buổi học synthetic tại thời điểm seed; tạo buổi học mới trong staging nếu buổi đã kết thúc. Không upload dữ liệu thật.

## Kiểm thử trước deploy
- Backend unit/integration (bao gồm staging policy, HTTP boundary, bảo vệ project, bundle, fixture và smoke giả lập).
- Firestore rules staging chạy trên emulator localhost (project demo, Auth token có/không claim/verified/email/UID, kiểm tra quyền đọc và account controls).
- Flutter analyze/test và build Web staging với config giả, không dùng Firebase cloud. CI dùng project ID giả, production không được thay đổi.
- Đây là bước chuẩn bị; cần chạy smoke trên project cloud thực tế và kiểm thử UAT trước khi mở rộng. Không chuyển `main` hay triển khai production.
