# Lớp tự quản và lịch sử học kỳ (Account V2, development)

Nhánh `feature/self-managed-classes` kế thừa `feature/attendance-analytics`.
Không thay đổi quyền chính thức của trường, không deploy Firebase.

## Luồng người dùng

- Tài khoản Firebase đã xác minh email → workspace → **Tạo lớp tự quản**.
  Nếu đã chọn trường trong danh mục với vai trò giảng viên, đường dẫn
  **Trường chưa sử dụng app?** điền sẵn tên trường. Có thể nhập tên trường
  chưa có trong danh mục hoặc để trống. Tên này luôn chưa được xác minh.
- Giảng viên nhập môn, mã môn, mã lớp, năm học (YYYY-YYYY), học kỳ 1–3,
  số tuần 1–24, 1–3 buổi lặp hằng tuần trong cùng tuần đầu tiên. Giờ VN
  (Asia/Ho_Chi_Minh), không qua nửa đêm. Server từ chối giờ trùng trong
  mẫu lịch cùng lớp, buổi đã bắt đầu, hoặc ngày bắt đầu quá một năm.
- Mở lớp từ danh sách lớp tự quản → Mời sinh viên. Mã mời ngẫu nhiên 128 bit
  (`qrc1.`), QR riêng biệt với mã điểm danh `qra1.`, hết hạn tối đa 7 ngày
  hoặc khi học kỳ kết thúc. Tạo mã mới vô hiệu mã cũ ngay; không xoá sinh viên.
- Sinh viên đã xác minh email → Tham gia lớp tự quản → nhập mã hoặc quét QR
  (camera chỉ khởi động khi chọn quét; từ chối quay lại màn trước).
  Xác nhận tham gia, không qua phê duyệt trường. Lớp xuất hiện trong workspace.
  Tối đa 120 sinh viên/lớp. Gia nhập muộn chỉ nhận các buổi chưa bắt đầu,
  không tạo điểm danh/vắng cho buổi đã qua. Điểm danh QR, xin nghỉ, báo nghỉ và học
  bù, nhắc lịch và thống kê Excel sử dụng logic Account V2 hiện hành.
- Mỗi lớp/học kỳ là một workspace riêng. Lọc năm học/học kỳ; phân nhóm
  hiện tại/sắp tới và đã kết thúc. Mở lớp kỳ trước, chọn tuần trong lịch
  hoặc điểm danh. Kỳ kết thúc tự động khi hết Chủ nhật tuần cuối (UTC+7).
  Không cần cron lưu trữ; backend so sánh timestamp mỗi lần ghi.
  QR/check-in, sửa điểm danh, xin/duyệt nghỉ, huỷ/dạy bù và mã mời mới bị
  chặn; hồ sơ lịch sử và thống kê vẫn đọc được. Thông báo lịch không gửi
  sau khi kỳ kết thúc. Buổi dạy bù phải nằm trong kỳ.
  Tạo lớp cho kỳ sau không ghi đè kỳ trước.

## Phân quyền và dữ liệu

- ID `self-<32 hex>` dành riêng. Root `independent_classes/{classId}` không
  nằm trong catalogue `schools`; client không có quyền đọc/ghi trực tiếp.
  Membership server-issued nằm ở `users/{uid}/memberships/{role}__{classId}`,
  có `kind: independent` cùng metadata học kỳ để hiển thị danh sách.
  Chỉ API đã xác thực mới cấp membership. Không tự cấp quyền school admin,
  không tạo trường chính thức, không sửa hồ sơ legacy.
- Canonical timetable, projections, attendance evidence, leave, notifications
  và audit dùng cùng cơ chế hiện tại nhưng lưu dưới root lớp tư nhân.
  Học bù dùng roster hiện tại của lớp; lịch cũ giữ nguyên roster thời điểm
  đã dạy. Hệ thống ghi audit thay đổi lịch, không đưa lớp vào báo cáo đại diện
  trường. Platform analytics chỉ nhận số đếm hoạt động tổng hợp.
- Invite digest lookup `independent_invites`, plaintext chỉ đọc được qua API
  owner trong `independent_classes/{id}/private/invite`. Không ghi mã vào
  danh mục hoặc tài liệu membership. Tạo lớp có requestId idempotent,
  giới hạn 10 lớp/ngày/tài khoản; tạo/gia nhập/đổi mã là transaction.
- REST POST `/v1/independent-classes/{create,join,invite,rotate}`.
  Các endpoint schedule/attendance/leave/notifications/analytics tái sử dụng
  path `/v1/schools/{scopeId}`; đối với ID độc lập, weekOffset 0 là tuần đầu,
  không phụ thuộc ngày hiện tại. Schedule GET không truyền weekOffset chọn
  tuần hiện tại trong kỳ (clamp 0..N-1). Trường chính thức giữ +/-12 tuần
  theo ngày hiện tại. Chặn school admin/timetable import vào ID độc lập.
- Scheduler reminders dùng collectionGroup timetable_sessions cho cả hai
  root; thêm trigger `qrIndependentNotificationPush`. Các index hiện có
  áp dụng cho collection group cùng tên.

## Giới hạn và kiểm thử trước phát hành

- Hiện tại lịch mẫu được tạo khi tạo lớp; thay đổi lịch sau đó bằng báo nghỉ
  hoặc dạy bù. Chưa có thêm/bớt lịch định kỳ sau khi tạo, loại sinh viên,
  hoặc kiểm tra trùng giờ giữa các workspace khác nhau. Chưa có lịch tổng
  hợp nhiều lớp trong một dashboard; chuyển lớp trong workspace.
- Hỗ trợ giờ VN trong nhánh này; chưa hỗ trợ lịch lặp theo múi giờ có DST.
  Không tự ghép lớp tự quản với trường chính thức khi trường tham gia sau.
  Cần quy trình chuyển dữ liệu riêng, có xác minh.
- `cd functions && npm test` chạy mock repository/HTTP; kiểm thử tạo lớp,
  join/rotate, quyền, lịch sử nhiều năm, QR/nhắc lịch và dạy bù.
  Thêm Flutter unit test `test/independent_term_test.dart`.
- Trước khi merge/deploy: chạy Flutter analyze/test, Firebase Auth/Firestore/
  Functions emulator (rules, transaction, index), hai thiết bị thật
  giảng viên/sinh viên (camera cấp quyền/từ chối, QR, GPS, FCM), test tải.
  Account V2 và REST API cần cấu hình development như các nhánh trước.
