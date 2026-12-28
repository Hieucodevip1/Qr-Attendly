# Kiểm thử chịu tải tăng dần và cô lập lỗi

Nhánh `feature/advanced-system-resilience` đo trước khi quyết định tối ưu
hoặc triển khai dịch vụ dự phòng. Chỉ dùng dữ liệu giả lập trên Auth,
Firestore và Functions emulator với Account V2 strict rules. Không dùng
tài khoản thật, FCM/SMS thật, API trường thật, hoặc project cloud.

| Profile (sinh viên) | Trường | Lớp/trường | SV/lớp | Giới hạn tác vụ đồng thời |
| ---: | ---: | ---: | ---: | ---: |
| 100 | 2 | 1 | 50 | 24 |
| 500 | 5 | 1 | 100 | 36 |
| 1000 | 5 | 2 | 100 | 48 |
| 5000 (tùy chọn) | 10 | 5 | 100 | 60 |

Số SV là số identity trong fixture, **không** phải số kết nối đồng thời.
Giới hạn tác vụ áp dụng cho toàn bộ trường, không nhân theo lớp/trường.
Đo số HTTP request thực sự đồng thời và đỉnh số tác vụ ở mỗi giai đoạn.
Các profile không thay đổi giới hạn của bộ kiểm thử multi-school tiêu chuẩn.

## Cách chạy

CI chỉ chạy ladder 100 → 500 → 1000 ở nhánh feature này, mỗi mốc dùng
emulator mới; mốc tiếp theo chỉ chạy khi mốc trước thành công. Các job
regression hiện có tiếp tục chạy. Tệp JSON tổng hợp được lưu 7 ngày,
kể cả khi một mốc thất bại.

Ví dụ chạy local sau khi cài Node 22, Java 21, Firebase CLI 14.27.0 và
`npm --prefix functions ci`:

```sh
GCLOUD_PROJECT=demo-qr-attendly QR_ADVANCED_PROFILE=100 QR_PERF_TIMING=1 \
  QR_MULTI_REPORT_PATH=/tmp/qr-capacity-100.json \
  firebase emulators:exec --project demo-qr-attendly \
  --config firebase.account-v2-dev.json --only auth,firestore,functions \
  "npm --prefix functions run test:capacity"
```

Không kết hợp `QR_ADVANCED_PROFILE` với các biến `QR_MULTI_*` cấu hình
số trường, lớp, sinh viên, concurrency. Chỉ thử 5000 khi các mốc trước đạt
và môi trường có tài nguyên phù hợp; mốc này vẫn giới hạn 60 tác vụ đồng
thời, không chứng nhận 5000 request đồng thời.

## Kịch bản và đánh giá

- Đồng thời mở phiên QR, tăng dần số lượt quét. Khi đang quét, một nhóm
  sinh viên đã điểm danh đọc lịch, hộp thông báo và dữ liệu trợ lý từ
  analytics API; giảng viên đọc báo cáo lớp được giao.
- Kiểm tra nhất quán điểm danh, lượt trùng, QR hết hạn/hết phiên, phân quyền
  trường/lớp, khi một trường bị tạm ngưng, lịch tổng hợp và sự phục hồi.
  Các ca từ chối có chủ đích phải giữ nguyên kết quả an toàn.
- Báo cáo p50/p95/p99/max, số request, status, đỉnh in-flight, số tác vụ
  mỗi giây, hàng đợi ở **bộ phát tải** (không phải hàng đợi server), thời gian
  backend nếu có, và kết quả đối soát. Phân biệt latency HTTP 200 với
  tất cả request (bao gồm từ chối hợp lệ), và độ trễ một thao tác điểm danh
  có thể gồm nhiều HTTP request. Hàng đợi phát tải không được cộng vào
  các percentile HTTP.
- Nếu xảy ra lỗi ngoài dự kiến, dừng ladder và phân tích JSON. Không nới
  lỏng xác thực, QR, rules hoặc bỏ qua lỗi để đạt mốc cao hơn.
- `advanced-resilience.test.cjs` tiêm độ trễ vào analytics, lỗi đọc thông
  báo và lỗi nguồn membership ở adapter in-memory: chứng minh cô lập logic,
  fail-closed khi mất nguồn quyền, phục hồi và idempotency. Đây **không**
  phải kiểm thử failover hạ tầng. Bộ drill hiện có còn kiểm tra lỗi worker
  thông báo/đồng bộ trường bằng lỗi giả lập.

## Quyết định sau khi đo

Số liệu emulator chỉ là baseline để so sánh với lần chạy cùng điều kiện,
không phải SLA hay cam kết khả năng Firebase production. Ưu tiên xác định
điểm nghẽn ở truy vấn, xác thực, giao dịch hoặc hàng đợi, tối ưu và đo lại.
Chỉ lên kế hoạch service dự phòng sau khi kiểm chứng yêu cầu sẵn sàng,
dependency chung, tính nhất quán, mục tiêu RTO/RPO, kiểm thử chuyển đổi
và chi phí ở staging riêng đã được cấp quyền. Không tự động đổi cấu hình
production hoặc nhân bản cơ sở dữ liệu ở nhánh này.
