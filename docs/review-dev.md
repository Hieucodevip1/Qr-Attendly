# Duyệt thành viên trên DEV

Chỉ dùng dữ liệu giả lập, project qr-attendly-695d7. Chạy flutter test và npm --prefix tools/firestore-rules-tests test trước khi deploy rules DEV.

1. Đăng nhập Google bằng tài khoản quản trị thử nghiệm riêng, lấy UID từ Authentication → Users.
2. Trong Firestore Console tạo admins/{UID quản trị} với role (string) = admin và schoolId (string) = demo-b. Quản trị toàn hệ thống dùng role = platform_admin và chỉ cấp cho người vận hành tin cậy. Không thêm quyền vào tài khoản xin duyệt.
3. Firestore → Indexes → Single field → thêm cấu hình cho collection group membership_requests, trường schoolId, bật Ascending cho Collection Group (giữ chỉ mục Collection). Chờ tạo xong. Platform admin xem toàn bộ, không cần lọc này.
4. Đăng nhập lại bằng Account V2 → Trường của bạn → Duyệt yêu cầu tham gia trường. Đối chiếu UID của người gửi với Authentication và hồ sơ trường trước khi chọn Duyệt. Chính chủ không tự duyệt được.
5. Người gửi bấm Tải lại trạng thái. Kiểm tra users/{UID người gửi}/memberships/student__demo-b có status active. Nếu từ chối thì không tạo quyền. Quyết định cuối cùng, chưa hỗ trợ gửi lại.
6. Quyền mới chưa dùng cho dashboard cũ. Cần tiếp tục chuyển các truy vấn và quyền học vụ theo membership. Bản thử nghiệm đọc danh sách theo trường và lọc pending tại ứng dụng. Không dùng production vì các collection cũ chưa cô lập hoàn toàn.
