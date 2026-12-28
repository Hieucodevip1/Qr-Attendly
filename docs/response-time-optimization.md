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

## QR load bottleneck follow-up

Run 52296233694: 1,000 completed (48 peak HTTP in-flight). Successful
check-in HTTP p95 1.850 s, logical QR check-in p95 5.397 s,
open QR p95 10.379 s. In the first 5,000 cohort (50 simultaneous opens,
100 students/class), only 3 of 50 open requests returned 200 and 47
had transport errors. Among the three successes, HTTP p95 32.937 s,
outside-handler p95 29.774 s, handler p95 11.394 s (percentiles are
not additive). Firebase Functions Emulator logged repeated function load
failures and many notification trigger executions even though their
emulator handlers do not send FCM. The exact resource exhaustion mechanism
is not proved; a cloud capacity limit cannot be inferred.

### Two separate diagnostic lanes

1. **Full Firebase Functions emulator:** unchanged 1,000-student profile;
   full regression suites still run with Functions, auth, Firestore,
   trigger registration, rules, and all business workflows.
2. **Persistent HTTP backend:** separate loopback-only Node process
   reuses the exact Firebase SDK wiring and API handler from the deployed
   `qrApi` function. Auth/Firestore emulators and strict rules remain real.
   No Functions Emulator worker launches, trigger registration, FCM, real
   school service, or cloud resources. The host is intentionally a
   diagnostic, not a replacement deployment, and not a full-system
   capacity test. HTTP JSON transport and error/status headers are covered
   by tests; full HTTP middleware/runtime regression remains in lane 1.

The matching 1,000 control and 5k/10k/20k/50k sustained ladder use the
same workload, bounded HTTP demand, 35-second diagnostic timeout,
15-second client deadline measurements, 20-second QR rotations and
10-minute sessions. No retry on unknown transport results and no fake
authentication, notifications, attendance writes or test-only data
paths. 503 analytics overload can be deferred only under the existing
explicit read-only policy. Strict cross-tenant checks and canonical
record/device/inbox counts still apply. The independent two lanes
start concurrently, so a Functions emulator failure cannot suppress
the backend diagnostic; merge still requires all required tests.

Each direct run records its transport mode and separate process CPU,
peak RSS, event-loop delay, peak handler in-flight, completed requests
and host errors. These metrics are from one local persistent process,
not the deployed functions' instance limits. The 10k–50k levels are
accumulated cohorts, not thousands of simultaneous HTTP requests.
Results cannot certify production, push-delivery capacity, or disaster
recovery; testing those needs an approved staging environment.

Run a direct 5k test (new empty report directory, fresh local emulators):

```sh
GCLOUD_PROJECT=demo-qr-attendly QR_SCALE_PROFILE=5000 QR_PERF_TIMING=1 \
  QR_SCALE_REPORT_DIR=/tmp/qr-direct-5000-fresh \
  firebase emulators:exec --project demo-qr-attendly \
  --config firebase.account-v2-dev.json --only auth,firestore \
  "npm --prefix functions run test:direct-scale"
```
