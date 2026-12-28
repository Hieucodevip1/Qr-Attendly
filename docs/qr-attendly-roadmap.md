# QR Attendly — lộ trình triển khai

Mục tiêu: ứng dụng đa trường, dùng thử khi chưa có API, theo đề tài
thực tập Flutter / REST API / Firebase Push, tiến tới phát hành CH Play.

## Quyết định nghiệp vụ
- Một tài khoản QR Attendly (email / Google) có nhiều membership; mỗi membership
  có trường, vai trò, trạng thái xác minh. Không cấp quyền chỉ dựa trên lựa chọn UI.
- Đại diện trường gửi yêu cầu; platform admin xác minh và duyệt.
- Trường thử nghiệm và dữ liệu chuyên cần thử nghiệm không có giá trị chính thức.
- Giảng viên thử nghiệm có thể tạo lớp/phiên thử nghiệm. Trường chính thức:
  phòng đào tạo xếp lịch, giảng viên được phân công mới mở phiên.
- QR động 15–30 giây, bán kính mặc định 50 m (giới hạn do trường thiết lập),
  kiểm tra độ chính xác và xác thực bằng thời gian server. Giới hạn thiết bị
  theo phiên, không khóa vào một thiết bị vĩnh viễn.
- Đúng giờ / đi muộn / vắng / có phép; xin nghỉ và xét duyệt; có thể mở thêm
  phiên; xác thực online, điểm danh thủ công có lý do và audit log.
- Không thu thập GPS liên tục; GPS và QR chỉ hạn chế chứ không loại bỏ gian lận.

## Công nghệ / phân chia
Flutter + GetX + Dio (REST API), Firebase Auth, Firestore, Cloud Functions,
Firebase Cloud Messaging. REST API do Cloud Functions cung cấp ban đầu;
khi có API trường, thêm adapter phía backend. Không đưa khóa FCM hay mật
khẩu cổng đào tạo vào app. Web quản trị dùng Flutter Web, app chung GV/SV.

## Thứ tự triển khai
1. `feature/multi-school-auth`: branding, auth UI, email/Google, danh mục
   quốc gia, tìm kiếm trường, membership, chuyển không gian.
2. `feature/backend-security`: dev/prod, rules và kiểm thử emulator,
   membership authorization, migration, REST API/DTO, Dio/interceptors.
3. `feature/admin-portal`, `feature/school-management`: web/mobile admin,
   yêu cầu tạo trường, duyệt và nhập danh sách.
4. `feature/timetable`: phòng đào tạo, lịch theo múi giờ, import và API.
5. `feature/attendance`: phiên, token QR ngắn hạn, GPS, enrollment, device,
   idempotency, audit và server-side validation.
6. `feature/attendance-reports`, `feature/leave-request`.
7. `feature/push-notifications`: FCM, token lifecycle, đối tượng đúng trường/lớp.
8. `feature/internationalization`: kiểm tra VI/EN, light/dark, responsive.
9. `release/1.0.0`: Android thật, camera/GPS/FCM, privacy, xóa tài khoản, closed test.
10. `feature/school-api`: API/SSO khi được trường cung cấp hợp đồng tích hợp.

Các nhánh feature chỉ hợp nhất develop khi đã kiểm thử; main chỉ nhận release.

## Mốc 1A.1 (bản hiện tại)
- Dùng chung theme/brand mark cho chào mừng và toàn bộ màn auth.
- Chọn ngôn ngữ tại trang chào mừng.
- School picker theo countryCode, tên / mã, bỏ dấu tiếng Việt; chỉ hiện dữ liệu
  thật từ catalogue Firestore. Quản trị thêm countryCode cho trường mới.
- Đăng nhập email chung cho tài khoản cũ: Firebase Auth trước rồi tải chính
  xác các profile theo UID từ server; không dò email theo mã công khai.
  User có profile duy nhất được chuyển vào dashboard tương ứng. Nếu chưa có
  profile, hai profile hoặc override sai trường, không tự cấp quyền.
- Giữ cách đăng nhập mã SV/GV và đăng ký hiện tại trong thời gian chuyển đổi.

Google, đăng ký tài khoản độc lập và membership đa trường tiếp tục ở mốc 1A.2 bên dưới.
Không được chỉ đổi schoolId trong GetStorage để giả lập quyền đa trường:
các rules, dashboard, queries và ID lớp hiện tại còn dựa vào profile cũ.
Bước 1A.2/2 cần thiết kế backend membership và migrate có kiểm thử trước khi
cho người dùng chuyển trường/role. Cần bỏ public profile lookup cũ, thu hẹp
rules đọc/ghi dữ liệu theo trường, bảo toàn tài khoản hiện tại.
Không deploy rules hoặc dữ liệu lên Firebase production trong bản UI này.


## Mốc 1A.2 — Account V2 (development preview)
- Thông tin liên hệ hiện hành: duchieungopt@gmail.com.
- Đăng ký identity qua email (xác minh trước yêu cầu trường) hoặc Google
  Firebase OAuth, lựa chọn workspace sau đăng nhập.
- Yêu cầu tham gia nhiều school/role, trạng thái pending; không tự cấp quyền.
- Chọn hồ sơ cũ duy nhất từ server; có thể quay lại workspace qua Cài đặt.
- Bổ sung Firestore Rules dành cho dev và kiểm thử emulator. Xem
  [account-v2-dev-setup.md](account-v2-dev-setup.md). Chưa deploy hoặc kiểm
  thử trên hệ thống thật. Flag `QR_ACCOUNT_V2` mặc định tắt.
- Tiếp theo: backend-security, mô hình active memberships, quy trình duyệt
  và trial class, migration dữ liệu, bảo vệ API/rules trước khi cho phép
  chuyển đổi nhiều workspace với quyền độc lập.

## Mốc REST API foundation
- Nhánh `feature/rest-api-foundation`: HTTP Functions v2, kiểm tra Firebase ID token và membership theo trường/vai trò trên server.
- Flutter dùng package `http` đã có trong lockfile thay vì thêm Dio ở mốc này. Chỉ là lựa chọn thư viện vận chuyển, không đổi hợp đồng REST.
- Kiểm thử local bằng project giả lập `demo-qr-attendly`; lịch demo được gắn nhãn. Không deploy DEV hoặc tạo hóa đơn khi chưa có quyết định.
- Xem [rest-api-foundation.md](rest-api-foundation.md). Bước kế tiếp là timetable và adapter dữ liệu trường, sau đó attendance.

## Mốc lớp tự quản (development)
- `feature/self-managed-classes`: tài khoản xác minh email có thể tạo lớp
  độc lập, sinh viên tham gia bằng mã/QR, lưu lịch và điểm danh theo học kỳ.
  Dữ liệu tách khỏi trường chính thức và tự chuyển chỉ đọc khi kết thúc kỳ.
- Xem [self-managed-classes-dev.md](self-managed-classes-dev.md) cho phạm vi,
  giới hạn và kiểm thử cần làm trước khi phát hành.

## Mốc staging kín (release candidate)
- Tách Firebase, API, rules và Web build khỏi project production. Chỉ dữ liệu
  giả lập, tester được mời, không bật FCM/workers tích hợp thật.
- Công cụ plan/prepare/deploy/smoke yêu cầu project staging cụ thể và xác nhận
  trước khi ghi cloud; seed synthetic riêng, mật khẩu ngẫu nhiên.
- Xem [staging-environment.md](staging-environment.md). Sau khi CI qua, cần
  quản trị viên cấp project staging riêng và kiểm thử UAT trên cloud/thiết bị.
  Chưa triển khai production, không merge main.

## Demo trường thực tế và trợ lý (feature sequence)
- `feature/realistic-school-demo`: dữ liệu trường riêng tư chỉ ở emulator local;
  tài khoản sinh viên/giảng viên khởi tạo bằng mã, đổi ngay hoặc thiết lập sau
  theo phiên; đại diện/admin vẫn bắt buộc đổi mật khẩu ban đầu.
- `feature/timetable-conflict-display`: hiển thị các tiết trùng với
  cảnh báo tên môn trong phạm vi quyền, tách khỏi điểm danh vận hành đến khi
  được xử lý. [Hướng dẫn](timetable-conflict-display.md).
- `feature/onboarding-assistant`: hướng dẫn đăng nhập trường/cá nhân, đăng ký,
  lựa chọn và bỏ qua; ghi nhớ trên thiết bị, mở lại từ màn hình chào hoặc
  Cài đặt. Không tự cấp quyền camera/thông báo. [Hướng dẫn](onboarding-assistant.md).
- `feature/smart-academic-assistant`: trợ lý hỏi đáp tiếng Việt/Anh về
  điểm danh theo học kỳ/môn và lịch hôm nay/tuần này; chỉ đọc API đã được
  phân quyền, không dự đoán số liệu thiếu hay chỉnh sửa kết quả. Phiên bản
  đầu cho sinh viên/giảng viên, không dùng AI bên ngoài. [Hướng dẫn](smart-academic-assistant.md).
- Kiểm thử và tích hợp từng nhánh vào dev khi CI xanh, không thay đổi main.

## Kiểm thử tải nâng cao và khả năng chịu lỗi
- `feature/advanced-system-resilience`: đo tải hỗn hợp QR, lịch, thông báo
  và analytics 100/500/1000 sinh viên giả lập; chuẩn bị profile 5000 tùy chọn.
- Đo độ trễ và mức song song thực; đối soát dữ liệu, kiểm tra cô lập lỗi
  logic và quyền truy cập sau phục hồi.
- Đánh giá điểm nghẽn trước khi quyết định thiết kế dự phòng; không thay đổi
  main hoặc triển khai cloud. Xem [advanced-system-resilience.md](advanced-system-resilience.md).

## Tối ưu độ trễ và thử sustained load lớn
- `feature/response-time-optimization`: giao dịch analytics chỉ đọc,
  batch/overlap kiểm tra quyền hiện thời, bulkhead analytics và thông báo
  quá tải; không hạ chuẩn bảo mật điểm danh.
- Đo lại 1.000; ladder 5k/10k/20k/50k dữ liệu giả lập tích lũy trong từng
  emulator, cohort 5k, mức đồng thời giới hạn 60/72/84/96, dừng khi lỗi.
- Xem [response-time-optimization.md](response-time-optimization.md) trước
  khi cân nhắc service dự phòng hoặc staging có chi phí.
