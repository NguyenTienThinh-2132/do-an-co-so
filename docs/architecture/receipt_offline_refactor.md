# FinAI — Cải tiến đọc hóa đơn offline

## Phạm vi ngày 27/11/2026

Ứng dụng dùng Flutter và Dart trên Android. `image_picker` 1.2.4 cung cấp file ảnh camera hoặc thư viện. FinAI không truyền giới hạn kích thước hay chất lượng cho picker. Flutter chuyển đường dẫn file qua `InputImage.fromFilePath`, Android giải mã file từ URI. `google_mlkit_text_recognition` 1.0.3 khai báo thư viện Latin bundled `com.google.mlkit:text-recognition:16.0.1`. Ảnh và raw OCR được xử lý tại thiết bị. [Tài liệu ML Kit Android](https://developers.google.com/ml-kit/vision/text-recognition/v2/android).

Quy trình chính đi từ ảnh đến ML Kit, dựng bố cục, chọn các ứng viên, rồi điền bản nháp `ExpenseSheet` khi đủ bằng chứng. Người dùng xem lại, sửa và chọn ghép hay tạo khoản chi. OCR có thể chạy khi thiếu mạng. Đối soát và ghi tiền vẫn qua NestJS, Prisma và PostgreSQL.

## Audit và cải tiến

| Bước | Trước | Sau |
| --- | --- | --- |
| Ảnh | File từ picker đi thẳng vào ML Kit. Hash trên file nguồn. | Chẩn đoán hiển thị kích thước file được giao cho OCR, số dòng, góc, confidence và các dấu hiệu ảnh nhỏ hoặc không có chữ. Chưa có biến đổi pixel mặc định. |
| Bố cục | Ước lượng độ nghiêng và nối dòng lân cận, sau đó dùng chuỗi. | Giữ ID, block và tọa độ gốc qua bộ dựng hàng. Xoay hệ tọa độ đọc theo các dòng đủ rõ khi chúng đồng thuận về hướng. Độ nghiêng còn lại dùng trung vị. Ghép gần theo chiều cao chữ, ưu tiên hàng gần nhất không chồng cột. Nhãn đứng riêng chỉ lấy số hàng kế bên nếu đủ gần. |
| Tổng tiền | Nhãn, điểm và kiểm tra số học. Một số ca nhập nhằng chỉ trả danh sách. | Tách vai trò số phải trả và số đã thanh toán. Nhiều tổng khác nhau hay phép đối chiếu mâu thuẫn chặn tự điền. Tổng các dòng hàng chỉ củng cố một số đã thấy trên bill khi có đủ cột và từng dòng khớp số lượng × đơn giá. Điểm tối thiểu 8 và khoảng cách 3 hiện được giữ. |
| Ngày, giờ | Cùng dòng hoặc mẫu ngày đã hỗ trợ. | Cho phép ghép nhãn ngày hay giờ hợp lệ ở hàng bên cạnh. Ngày mua, ngày trả tiền, ngày in và giờ ra được phân biệt. Mã phiếu có dạng ngày, hạn thanh toán và giờ vào bị loại khỏi đề xuất ngày lập. |
| Form | Tự điền số, ngày và tiêu đề rồi cho sửa. | Giữ số, ngày, giờ đã sửa tay khi đổi ảnh. Khi có mâu thuẫn, hiện cảnh báo cùng ứng viên. Phiếu tạm tính hoặc chưa thanh toán hiện lời nhắc kiểm tra khoản đã chi trước khi lưu. |

ML Kit nhận được chữ ở ảnh thử xoay 90°, nhưng nhãn và số nằm theo trục khác nên parser cũ bỏ sót tổng. Dữ liệu mới được chiếu vào hệ tọa độ đọc và giữ bounding box gốc để đối chiếu. Ở ảnh làm mờ, OCR còn số đúng dưới dạng ứng viên nhưng nhãn tổng bị mất. Đây là ca cần người dùng xác nhận. Chưa có số liệu riêng cho EXIF chỉ xoay bằng metadata, nhòe do chuyển động, mất góc phối cảnh hoặc camera trên thiết bị thật.

### Tệp triển khai

- [Bố cục](../../lib/features/receipts/domain/receipt_layout.dart) và [parser](../../lib/features/receipts/domain/receipt_parser.dart) xử lý dữ liệu OCR và giữ bằng chứng.
- [Scanner Android](../../lib/features/receipts/data/receipt_scanner.dart) và [form khoản chi](../../lib/features/dashboard/presentation/widgets/expense_sheet.dart) nối nội dung đọc được vào bản nháp.
- [Màn debug](../../lib/dev/main_receipt_debug.dart) và [benchmark Dart](../../tool/receipt_benchmark.dart) thu thập và chấm kết quả cục bộ.
- [Test parser](../../test/unit/features/receipts/receipt_parser_test.dart) và [test form](../../test/widget/features/receipts/receipt_expense_test.dart) kiểm tra các lỗi mới.

Không có dependency, model hay migration bổ sung trong lượt refactor này.

## Công cụ debug và cách đo

Chạy entry point chỉ dùng trong bản Android debug.

```powershell
flutter run -d emulator-5554 -t lib/dev/main_receipt_debug.dart
```

Chọn ảnh hoặc chụp ảnh, rồi xem hoặc sao chép JSON. **Xóa kết quả** xóa bản xem trong phiên debug. Báo cáo này chỉ giữ trong bộ nhớ trừ khi người dùng chủ động sao chép. File ảnh tạm do picker quản lý. Chỉ lưu JSON đã che thông tin cần bảo mật trong thư mục thử nghiệm. Form dùng hằng ngày không in raw OCR ra log.

Báo cáo có kích thước ảnh từ file, thông số OCR, raw text, block, dòng, element, bbox, góc, confidence nếu SDK trả về, hàng đã tái dựng, phân vai, điểm từng bằng chứng, lý do chọn, mâu thuẫn và thời gian hash, OCR, phân tích. Điểm parser là heuristic riêng. Confidence của ML Kit mô tả nhận diện chữ. Kết quả đối soát là một bước riêng trên sổ tài chính.

Dùng cùng JSON OCR để so parser trên host. Ví dụ cấu trúc manifest bên dưới có giá trị minh họa. `ocr` trỏ tới JSON debug đã lưu, tính từ thư mục chứa manifest. Có thể dùng `lines` trực tiếp cho fixture parser, mỗi dòng gồm `text`, `box` theo thứ tự trái, trên, phải, dưới và `angle` nếu có.

```json
{
  "cases": [
    {
      "id": "case-001",
      "documentId": "document-001",
      "group": "seller-layout-a",
      "split": "development",
      "ocr": "case-001-ocr.json",
      "expected": {
        "amount": { "state": "present", "value": 85000 },
        "day": { "state": "present", "value": "2026-11-26" },
        "time": { "state": "absent" },
        "merchant": { "state": "unreadable" }
      }
    }
  ]
}
```

```powershell
dart run tool/receipt_benchmark.dart path/to/manifest.json
```

- Các tập hợp lệ là `development`, `validation`, `holdout`. Ảnh cùng hóa đơn dùng chung `documentId`. Mẫu cùng cửa hàng hoặc họ bố cục dùng chung `group`. Công cụ từ chối nhóm bị trộn giữa các tập.
- Cần ghi nhãn tổng tiền, ngày lập, giờ và merchant riêng. Trong hồ sơ tập ảnh nên thêm trạng thái thanh toán nếu biết, định dạng ảnh, loại biến đổi, trường thiếu và trường mờ. Dùng VND nguyên, ngày `yyyy-MM-dd` và giờ `HH:mm`. Có thể bỏ một khóa nếu ca đó không chấm trường tương ứng.
- Báo cáo cho số tự điền đúng, sai, sai khi trường bị thiếu, ca có ứng viên nhưng cần xác nhận, coverage và độ đúng theo từng trường. Thời gian parser đo trên máy chạy Dart. Thời gian OCR lấy từ Android nếu có trong JSON. Số mẫu nhỏ chỉ báo p50.
- Khi phân tích thủ công, phân biệt lỗi OCR đọc chữ, lỗi tái dựng bố cục, lỗi hiểu vai trò, trường thực sự thiếu, lỗi chuẩn hóa và lỗi truyền kết quả vào form. Chụp cùng tài liệu nhiều cách vẫn là một nhóm. Với 60–120 ảnh thật đủ đa dạng, khóa bộ holdout trước khi chỉnh ngưỡng. Có thể so thêm số thao tác, tỷ lệ đọc lại vùng, dung lượng và bộ nhớ khi có cấu hình đo.

## Kết quả A/B và giới hạn

Baseline lấy từ mã đang chạy trước lượt sửa. Replay cùng dữ liệu trên 12 ca phát triển gồm 4 ảnh thật đã có, 1 ảnh hóa đơn tổng hợp, 3 biến thể tạo từ ảnh thật và 4 fixture chữ. Đây là kiểm tra hồi quy và căn nguyên. Repo chưa có tập ảnh thật độc lập đã gán nhãn.

| Chỉ số trên bộ phát triển | Parser cũ | Parser mới |
| --- | ---: | ---: |
| Tự điền đúng tổng tiền trên 9 ca có tổng | 6 | 8 |
| Ca có tổng nhưng cần nhìn ứng viên | 3 | 1 |
| Tổng điền sai hoặc tự điền khi thiếu | 0 | 0 |
| Giờ tự điền đúng trên 3 ca có giờ lập | 2 | 3 |
| Điền nhầm ngày khi thiếu ngày lập | 1 | 0 |
| Tên tự điền đúng trên 5 ca có tên | 4 | 5 |

Hai ca tổng cải thiện là ảnh xoay 90° và fixture có tổng thiếu nhãn nhưng khớp bảng hàng. Ảnh bị cắt mất tổng giữ trạng thái cần nhập. Ảnh làm mờ còn tổng đúng trong danh sách xác nhận. Ca ngày sai ở baseline đến từ số phiếu có hình thức giống ngày.

Tập này chưa đủ để kết luận mục tiêu 98% tổng chính xác khi tự điền, 85% tự điền đúng tổng trên ảnh đủ thông tin hay 95% ngày chính xác khi tự điền. Các mốc này dành cho thử nghiệm trên bộ ảnh độc lập.

### Kiểm thử đã chạy

- Baseline Flutter đạt 324 test. Bản cuối phân tích các file liên quan sạch và đạt 331 test Flutter, bao gồm parser, form và SQLite host. Sáu test dùng API riêng được bỏ qua ở lượt Flutter này. Test mới kiểm tra bố cục xoay, ngày giờ khác hàng, số phiếu dạng ngày, bảng hàng, tổng mâu thuẫn, ngày mua hoặc ngày thanh toán và giữ giá trị nhập tay khi API lỗi.
- Script HTTP đối soát qua 22 lần kiểm tra với PostgreSQL thử trước và sau khi sửa. Ca thử có hai thứ tự nguồn đến, phát lại cùng nguồn, ghi đồng thời, hai khoản cùng giá trong ngày, ghép và rollback khi thiếu tiền.
- Kiểm tra Android API 37 x86_64 bằng APK thử mới gọi cùng scanner. Tắt chế độ mạng trước khi mở app lần đầu và xác nhận Android báo không có mạng mặc định trước và sau. ML Kit trả dòng ở cả 8 ảnh. Sáu ảnh có tổng được tự điền đúng, gồm ảnh xoay. Ảnh mờ cần xác nhận và ảnh bị cắt mất tổng không điền. OCR từng ảnh khoảng 0,36–2,47 giây trên máy ảo, p50 khoảng 0,97 giây. Tập nhỏ chưa báo p95, RAM hoặc chênh lệch dung lượng ổn định. Đo này dùng ảnh file, chưa xác minh chụp camera hoặc EXIF trên điện thoại thật.

- Bản FinAI OCR Demo cuối cũng hiển thị được bản nháp 225.000 ₫ và lựa chọn ngày in 29/03/2019 lúc 23:59 khi máy ảo không có mạng mặc định và đã bỏ chuyển tiếp cổng API. Lượt thao tác dừng ở bản nháp. Kết nối máy ảo được khôi phục sau phép thử.

## Tài chính và các bước còn đợi dữ liệu

- SHA-256 tính trên bytes file nguồn chưa chỉnh. Hai endpoint `expense-matches` và `expense-reconciliation` cùng khóa sổ, idempotency và transaction PostgreSQL vẫn dùng luồng hiện có. Ghép nguồn giữ số tiền, ngày ghi sổ và hũ của khoản đã có. Backend xác nhận xong mới ack Inbox.
- Lượt này chưa bật OCR lại theo vùng, thay OCR engine hay lưu profile cửa hàng. Khi có đủ ca OCR thất bại, thử A/B cùng ảnh với tối đa một lượt toàn ảnh và hai lượt crop có dấu hiệu định vị. Cần ánh xạ tọa độ crop về ảnh gốc. Tránh xem nhiều lượt OCR trên cùng ảnh là bằng chứng độc lập.
- Nếu thử profile sau, lưu thông tin bố cục và vai trò đã xác nhận, phiên bản, số lần xác nhận và cách xóa hoặc vô hiệu hóa. Tránh lưu số tiền hoặc ngày cụ thể làm mẫu điền. Chỉ học từ bằng chứng OCR đã được người dùng ghép đúng và chỉ bật sau khi đo được ích lợi trên các ca chưa dùng để chỉnh.
