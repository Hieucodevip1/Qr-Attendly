# Tối ưu phản hồi và ladder tải kéo dài (development)

Baseline `8f49c78e92d68ead3cfe57754aa58da5add332ac`, run 52230756385,
1.000 sinh viên giả lập, 48 HTTP in-flight đỉnh: p95 HTTP check-in thành
công 3.497 s, thao tác check-in gồm QR refresh 10.198 s, lịch 1.659 s,
báo cáo sinh viên 15.901 s, báo cáo giảng viên 19.405 s (10 mẫu).
Các percentile khác nhau không cộng được; thời gian quá 15 s có thể vượt
timeout hiện tại của Flutter. Số liệu emulator thay đổi theo runner, không
thể suy ra SLA cloud.

## Thay đổi
- Tách giao dịch chỉ đọc của terms/meta/report khỏi transaction ghi policy.
  Đọc account control, trường, config, policy và grant trong cùng snapshot;
  bổ sung kiểm tra account restriction và owner lớp độc lập ở repository.
  Không dùng readTime quá khứ hay cache quyền. Transaction ghi policy/audit
  và điểm danh giữ nguyên.
- Đọc account control và gate mật khẩu độc lập song song sau xác thực; ưu
  tiên lỗi account restriction, không bỏ kiểm tra thu hồi token hoặc bỏ gate.
  Production không dùng demo credential; không giả định lợi ích ở production.
- Bulkhead per-process: tối đa 16 tác vụ analytics đọc nặng, trong đó tối đa
  4 tác vụ staff/platform; không có hàng chờ phía backend. Khi bận trả
  503 ANALYTICS_BUSY + Retry-After: 2; app hiển thị thử lại. Không áp dụng
  giới hạn này cho QR, lịch, thông báo hay ghi policy. Staging chia sẻ guard
  giữa các request. Đây là giới hạn ứng dụng từng runtime, không phải quota
  toàn hệ thống, không đảm bảo QR sẽ luôn chạy nếu Auth/Firestore/runtime
  chung bị lỗi hoặc quá tải. Tham số cần điều chỉnh theo staging.
- Đo thêm auth/access/repository/handler của analytics, số successful HTTP
  >= 15 s, số yêu cầu báo cáo bị từ chối tạm thời. Chỉ trong test, các tác vụ
  analytics được trả đúng lỗi busy được thử lại **một lần sau các lượt QR**,
  tối đa 4 song song; kết quả ban đầu vẫn được ghi. Không tự retry lỗi lạ,
  network, timeout hay thao tác ghi điểm danh.
- Client không tự retry storm; không phát sinh dữ liệu hoặc SMS/FCM thật.

## Ladder dùng cùng một emulator cho mỗi mốc

| Mốc tổng sinh viên | Nhóm 5.000 chạy liên tiếp | Trường/lớp mỗi nhóm | Giới hạn HTTP/tác vụ song song |
|---:|---:|---:|---:|
| 5.000 | 1 | 10 / 50 | 60 |
| 10.000 | 2 | 10 / 50 | 72 |
| 20.000 | 4 | 10 / 50 | 84 |
| 50.000 | 10 | 10 / 50 | 96 |

Mỗi cohort có account/trường/lớp độc lập và giữ nguyên giới hạn 100
SV/lớp. Dữ liệu của cohort trước vẫn nằm trong **cùng** Auth/Firestore
emulator; namespace không trùng, đối soát từng lớp và tổng record/device/
notification trên cùng DB. Mỗi cohort phải hoàn tất trước cohort kế tiếp,
mỗi mốc dùng emulator mới. Không kéo dài 10 phút mở phiên hoặc TTL QR
20 giây để đạt một số đẹp. Đây là kiểm thử sustained load và dữ liệu tích
lũy, **không phải** 50.000 HTTP request đồng thời hay một buổi có 50.000
người quét cùng lúc. Percentile từng cohort được lưu riêng, không lấy
trung bình percentile để gọi là p95 toàn mốc.

CI chỉ chạy ladder này trên `feature/response-time-optimization` sau khi
4 nhóm regression thành công. Đo lại 1.000 trước, rồi 5k → 10k → 20k → 50k.
Một lỗi, timeout, sai đối soát hoặc quyền sai sẽ dừng cấp tiếp theo; upload
report ngay sau mỗi mức, kể cả lỗi. Budget tối đa từng bước 12/25/40/65/95
phút (có thể dùng giờ CI; runner thiếu tài nguyên sẽ dừng, không tự deploy).
Không chạy ladder đắt tiền trên mọi push dev. Không gọi Auth, Firestore
hoặc Functions cloud, không nhúng dữ liệu cá nhân và không thay đổi
deployment capacity.

Ví dụ chạy mốc 5.000 trong thư mục report mới:

```sh
GCLOUD_PROJECT=demo-qr-attendly QR_SCALE_PROFILE=5000 QR_PERF_TIMING=1 \
  QR_SCALE_REPORT_DIR=/tmp/qr-scale-5000-fresh \
  firebase emulators:exec --project demo-qr-attendly \
  --config firebase.account-v2-dev.json --only auth,firestore,functions \
  "npm --prefix functions run test:scale"
```

## Quyết định hạ tầng tiếp theo

Sau khi có số liệu, xem xét p95/p99, thời gian vượt timeout 15s, tỷ lệ busy,
QR hết hạn, lỗi transport, throughput, và đối soát. Ưu tiên QR và đọc
lịch; nếu analytics vẫn chậm, cân nhắc riêng worker/endpoint analytics hoặc
projection báo cáo có version và quyền cập nhật chính xác. Nếu shared Auth
hay Firestore là điểm lỗi chung, nhân đôi API **không** giải quyết được.
Để chứng minh lưu lượng cùng thời điểm hàng nghìn tới 50.000 request trên
một dịch vụ cần staging được cấp quyền, tài nguyên/phí và kế hoạch tăng tải
phù hợp, metrics CPU/RAM/queue/Firestore, cùng thử failover thực tế. Chỉ
đề xuất hạ tầng dự phòng sau khi có số đo; không triển khai tự động.

## Kết quả thử đầu tiên (run 52233979239)
Bốn nhóm regression đạt; 1.000 sinh viên **không hoàn tất**:
660 lượt check-in riêng biệt thành công trước khi dừng, 16 QR expiry cần
refresh; một request lấy học kỳ của trợ lý bị timeout transport 35 s.
P95 HTTP check-in thành công 3.572 s (660 mẫu); logical 10.169 s.
Mixed schedule/inbox/student report/lecturer report p95 HTTP thành công
25.962/26.648/26.403/25.904 s; repository report p95 1.028 s (student),
2.426 s (lecturer); outside-handler report p95 25.619/23.768 s. Không
khẳng định nguyên nhân hạ tầng cụ thể từ các percentile này. Không có busy
503 trong lượt trên; bulkhead chưa được chứng minh hiệu quả trên cùng
emulator runtime. Không xóa hay đổi chuẩn lỗi, không tăng timeout để đạt.
Ladder 5k–50k bị skip, dev không merge.

Vòng sửa tiếp: chuyển inbox/list, đọc cấu hình nhắc từng lớp và tổng lịch
giảng dạy sang read-only; với người chưa bật nhắc, bỏ transaction kiểm tra
lặp trong emulator, không bỏ kiểm tra account/membership hoặc thông báo
thật. Đo pha của inbox và thêm dòng tóm tắt ngắn cho mỗi cohort. Các ghi
thông báo/đánh dấu đọc vẫn atomic. Chạy lại mốc 1k cùng cap 48, giữ nguyên
thời hạn QR, retry, timeout HTTP và mức công việc.
