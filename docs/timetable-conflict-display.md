# Hiển thị lịch học bị trùng (development)

- Mỗi trường/vai trò chỉ nhận lịch đã được cấp quyền. Với bộ demo private
  K46, API lịch tuần có thêm `reviewItems` tách khỏi `items`; tuần/học kỳ
  và timezone vẫn dùng phạm vi của trường. Canonical review lesson, tài khoản,
  membership, trường và lịch giờ được kiểm tra lại trước khi trả dữ liệu.
- Hiển thị tất cả buổi cùng ngày, cả chế độ lịch ngày và lưới tuần, đánh dấu
  buổi chờ xác nhận. Nếu có buổi trùng khác trong phạm vi người dùng thấy,
  hiển thị tên môn đó; nếu không, chỉ cảnh báo chung, không lộ lớp/môn khác.
- Buổi `pending_review` chỉ đọc, không tạo lịch vận hành, QR, điểm danh,
  xin nghỉ, nhắc lịch, tự động vắng mặt hay thống kê chuyên cần. Không sửa
  lịch gốc hoặc tự động phê duyệt/hủy. Buổi đã được xác nhận vẫn sử dụng các
  thao tác thông thường; trạng thái hủy không tạo cảnh báo xung đột.
- Lịch dạy tổng hợp nhiều trường cũng hiển thị lane chờ xử lý riêng và tên
  môn trùng trong phạm vi giảng viên. Đại diện trường xem trong Lịch cần
  kiểm tra; chỉ tên các môn thực sự trùng cùng phòng/lớp/giảng viên được nêu.
- Nếu không đọc được dữ liệu chờ xử lý, lịch đã xác nhận vẫn hiển thị
  (có cảnh báo chưa tải được phần trùng). Không dùng dữ liệu lỗi để mở quyền.
- 43 buổi tồn tại trong demo private K46 vẫn giữ nguyên quarantine, không
  thay đổi dữ liệu thật. Học phần thiếu thời gian vẫn ở danh sách chưa xếp
  lịch. Tính năng đọc lane này chỉ bật trong emulator profile demo đã được
  cô lập; staging/prod chưa được triển khai dữ liệu private.
- Các bài test dùng dữ liệu synthetic, không đưa mã sinh viên hay lịch thật
  vào Git. Kiểm thử API, tenant isolation, review outage, Flutter parser/UI,
  và tái chạy Firebase emulator.
