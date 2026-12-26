# Thêm trường và dữ liệu thử nghiệm

Dropdown đăng nhập/đăng ký đọc trực tiếp collection `schools` trong Firestore, không gắn cứng tên trường trong Flutter. Hiện repository không triển khai dữ liệu Firebase thật. Chỉ thêm các trường đã có dữ liệu hoặc dùng dữ liệu demo được ghi rõ.

## Thêm trường thử nghiệm qua Firebase Console (khuyến nghị dùng project dev)

Trong Firestore tạo các document sau; các trường dữ liệu là string, trừ khi được ghi khác:

| Collection / document ID | Trường dữ liệu |
| --- | --- |
| schools/demo-a | code: DEMO-A, name: Trường thử nghiệm A, countryCode: VN |
| schools/demo-b | code: DEMO-B, name: International Demo School, countryCode: SG |
| courses/demo-a-it | name: Công nghệ thông tin, schoolId: demo-a, year: Year 4 |
| courses/demo-b-it | name: Công nghệ thông tin, schoolId: demo-b, year: Year 4 |
| faculties/demo-a-cntt | code: CNTT, name: Công nghệ thông tin, schoolId: demo-a |
| faculties/demo-b-cntt | code: CNTT, name: Công nghệ thông tin, schoolId: demo-b |
| classes/DEMO-A-CNTT01 | maLop: DEMO-A-CNTT01, name: Lớp thử nghiệm A, schoolId: demo-a, facultyId: demo-a-cntt |
| classes/DEMO-B-CNTT01 | maLop: DEMO-B-CNTT01, name: Lớp thử nghiệm B, schoolId: demo-b, facultyId: demo-b-cntt |

Sau khi thêm, tải lại app và chọn trường demo. Đăng ký chỉ hiển thị ngành/lớp/khoa thuộc trường đã chọn. Dữ liệu cũ không có schoolId được coi là qnu. Dữ liệu demo không đại diện cho trường có thật.

## Quản lý trường qua app

Sau khi cấu hình rules trên **project dev**, tạo override `admins/{uid}` của tài khoản giảng viên quản trị trong Firebase Console: `role: platform_admin`. Đăng nhập tài khoản này, chọn Quản lý trường trên Dashboard và nhập mã/tên trường cùng mã quốc gia ISO 3166-1 alpha-2 (ví dụ VN, SG, US, GB). App thêm danh mục trường, không tự tạo ngành, lớp, khoa hay tài khoản. Nếu rules chưa được triển khai hoặc tài khoản chưa được cấp quyền, thao tác sẽ bị từ chối; không nới lỏng rules để khắc phục.

## Giới hạn

Danh mục trường không phải là bằng chứng nhà trường tham gia hệ thống. Xác minh theo danh sách do trường cung cấp, bảo mật login phía backend và migration ID/đọc dữ liệu liên trường vẫn cần hoàn thiện trước phát hành. Không triển khai rules mới lên Firebase thật chỉ để thử màn hình.

## Tìm kiếm quốc tế

Màn hình chọn trường hỗ trợ tìm tên hoặc mã (kể cả tiếng Việt không dấu) và
lọc theo quốc gia của những trường thực sự đã được cấu hình. Trường Quy Nhơn
cũ được hiển thị với VN nếu thiếu countryCode; trường khác thiếu dữ liệu
được ghi "Chưa xác định quốc gia". Không tạo trường giả khi Firebase thiếu dữ liệu.

DEMO-A và DEMO-B ở trên là hai trường **giả lập**, không phải trường đối tác.
Không thêm danh sách các trường thật nếu chưa xác minh việc tham gia.
