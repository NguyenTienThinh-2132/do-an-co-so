# FinAI — Kế hoạch quét hóa đơn và đối soát khoản chi

**Cập nhật 22/12/2026 · Đã triển khai ảnh, OCR và đối soát hai chiều · Đã đo trên 126 ảnh hóa đơn bằng máy ảo · Còn nghiệm thu trên điện thoại thật.**

Mục tiêu là giúp người dùng chụp hoặc chọn ảnh hóa đơn VND, tự điền số tiền và ngày lập, rồi xác nhận ghi vào FinAI. Một lần mua có thể có cả ảnh hóa đơn lẫn thông báo trừ tiền. Hai nguồn phải liên kết với cùng khoản chi khi người dùng xác nhận chúng thuộc cùng lần mua.

## Ghép OCR của Thịnh vào bản TV2/TV3 · 23/12/2026

- Các mục đo đạc ngày 22/12 bên dưới do Thịnh chạy trên bản OCR riêng, trước khi ghép. Lõi đọc tổng tiền và ngày giữ nguyên từng dòng khi ghép.
- Chat vẫn cần tổng in trên hóa đơn và số thực trả riêng nhau, nên parser tính thêm `printedTotal` và `paidAmount` từ nhãn gốc. Hai trường này không tham gia chấm điểm tổng tiền tự điền.
- Sau khi lấy mã, chạy `flutter pub get` vì có thêm `google_mlkit_document_scanner`.
- Ảnh trong `tool/receipt_samples/OCR_*` không vào Git. Chép tay trong nhóm.

## Tích hợp TV1 vào bản TV2/TV3 · 10/12/2026

- **Trang chủ / Dòng tiền → Thêm khoản chi → Quét hóa đơn** sử dụng form chung và kho dữ liệu tài chính hiện tại. Trên Android, người dùng có thể mở camera hoặc thư viện ảnh, kiểm tra dữ liệu OCR và chọn ghi mới hoặc ghép khoản chi có sẵn.
- **Công việc → Native Inbox → Hiện nội dung → Đối soát khoản chi** sử dụng bản nháp đã lưu của TV3. Hóa đơn cũng có thể chọn một bản nháp ngân hàng đang chờ. Bản nháp được đánh dấu đã lưu sau phản hồi thành công. Bản nháp đang chờ phản hồi từ API ghi chi cũ vẫn thử lại bằng `bank:<sourceKey>` và payload cũ.
- Hai migration `20261126090000_finance_expense_sources` và `20261126091000_expense_invoice_hint` bổ sung bảng nguồn và mã nhận diện hóa đơn. Backend đối chiếu cả nguồn đã gắn và yêu cầu ghi chi cũ theo `bank:<sourceKey>`. Hai thứ tự dùng API cũ và mới đều giữ một giao dịch.
- Đã tạo Prisma Client, build NestJS, chạy 94 unit test backend, 28 kiểm tra HTTP đối soát và 66 kiểm tra HTTP TV2 trên PostgreSQL test. Flutter analyze sạch. Bộ test Flutter có 326 ca đạt và 26 ca bỏ qua theo cấu hình. Hai test tài chính chạy riêng qua API thật đều đạt, gồm retry khi server đã commit. Các ca ghi sử dụng dữ liệu thử nghiệm.
- Build `flutter build apk --debug --no-pub -t lib/main.dart` thành công tại `build/app/outputs/flutter-apk/app-debug.apk`. Gradle tắt Kotlin incremental để build được khi plugin Flutter nằm trên ổ C và dự án nằm trên ổ D. ADB chưa thấy máy Android, nên ca camera và OCR trực tiếp trên bản gộp còn chờ kiểm chứng.

## Bàn giao TV1 trước khi tích hợp

- Mở **Trang chủ** hoặc **Dòng tiền → Thêm khoản chi → Quét hóa đơn**. Android cho chụp ảnh, chọn ảnh, xem kết quả và sửa trước khi đối soát. [Bộ đọc ảnh](../../lib/features/receipts/data/receipt_scanner.dart) dùng ML Kit Latin đóng gói, [bộ phân tích Dart](../../lib/features/receipts/domain/receipt_parser.dart) dùng cả chữ, tọa độ và phép tính kiểm tra. Khi mẫu thiếu bằng chứng, form hiện ứng viên hoặc cho nhập tay.
- Với thông báo trừ tiền đã đọc được, **Native Inbox → Hiện nội dung → Đối soát khoản chi** mở cùng form. Hai nguồn có thể ghép vào giao dịch đã ghi. Lưu nguồn và bút toán trong cùng transaction, rồi mới xác nhận sự kiện Inbox. Chi tiết giao dịch hiển thị loại nguồn và ngày trên nguồn.
- Chống lặp theo hash ảnh gốc và ID sự kiện. Ảnh chụp lại có hash khác. Khi đọc rõ mã số thuế, ký hiệu và số hóa đơn, tổ hợp ba trường giúp tìm ứng viên để người dùng kiểm tra. Cùng số tiền/ngày hoặc cùng nhận diện hóa đơn là gợi ý cần xác nhận. Có thể mở rộng tìm trong ba ngày trước và sau ngày đang đối soát.
- Backend có hai migration bổ sung dữ liệu nguồn. Áp dụng `prisma migrate deploy` cho PostgreSQL local đã chọn, tạo Prisma Client và khởi động backend theo [hướng dẫn chạy bản gộp](../integration/finai_progress_demo.md). Android chạy bằng `lib/main.dart` và `TASKS_API_BASE_URL` trỏ tới backend đã nâng cấp. OCR chạy trên máy, bước đối soát và lưu khoản chi cần API.
- Kết quả tự động gồm `flutter analyze` sạch, 317 test Flutter (có SQLite), thêm 6 test Flutter với API thật, 94 unit test và 45 HTTP test backend. [Script đối soát](../../backend/scripts/check-expense-reconciliation.mjs) qua 22 lượt HTTP trên PostgreSQL tạm. Kiểm tra cả hai thứ tự nguồn đến, ghép giữ số dư, gửi đồng thời, phát lại nguồn, retry và thiếu tiền. APK debug Android x64 đã build.
- Đã cài FinAI OCR Demo lên máy ảo Android API 37 (x86_64) và thử chọn ảnh từ thư viện. App đọc đúng 85.000 ₫, ngày 26/11/2026 lúc 16:30 và tên CÀ PHÊ MẪU từ ảnh kiểm thử. Dừng ở bản nháp để người dùng thử ghi sổ và quét lại. Còn nghiệm thu camera, OCR khi tắt mạng, thao tác Inbox và đo độ chính xác trên bộ ảnh hóa đơn thật.

- Đã quét lại ảnh bill Vinh Nguyen RES trên máy ảo. Parser lấy 225.000 ₫ từ dòng `T.Cộng 9 225,000` và đọc `Giờ in: 235900` thành 23:59. Form tự điền tiền và đưa `Dùng ngày in · 29/03/2019 · 23:59` để xác nhận bước tiếp theo.

- Đã quét lại ba mẫu trên emulator API 37 trong cùng form. Bill Đà Nẵng tự điền 3.976.000 ₫ và gợi ý dùng giờ ra 11/02/2016 lúc 22:33. Phiếu tạm tính 7.751.000 ₫ không in ngày. Phiếu MISA tự điền 1.795.000 ₫ và 24/03/2024 lúc 12:00.
- ML Kit cung cấp góc chữ để ghép nhãn và cột tiền trên ảnh nghiêng. Parser chấp nhận nhóm nghìn dạng `7751.000` trên dòng tổng, loại trường điện thoại/số phiếu, và cho xác nhận năm hai chữ số theo mốc 2000. Khoảng giờ có hai đầu trùng nhau được dùng như một giờ duy nhất, khoảng khác nhau cần chọn giờ. Khi đổi ảnh, tên do OCR điền được thay hoặc xóa nếu không có tên mới. Tên nhập tay được giữ.
- Lượt sửa qua 15 test chuyên biệt OCR và form, nằm trong 324 test Flutter đạt. Sáu test dùng API riêng được bỏ qua trong lượt hồi quy này. Kiểm tra ảnh thật dừng ở bản nháp trên máy ảo.

## Công nghệ sử dụng (cập nhật 22/12/2026)

| Phần | Thư viện / nguồn | Vai trò |
| --- | --- | --- |
| Đọc chữ (OCR) | [google_mlkit_text_recognition](https://pub.dev/packages/google_mlkit_text_recognition) 1.0.3, model Latin đóng gói | Mô hình học sâu của Google ML Kit chạy trên điện thoại, trả chữ kèm tọa độ, góc và độ tin cậy. Không cần mạng. |
| Chụp và làm sạch ảnh | [google_mlkit_document_scanner](https://pub.dev/packages/google_mlkit_document_scanner) 0.7.2 | Nút **Chụp hóa đơn** mở màn hình quét: tự nhận mép, cắt, nắn thẳng, khử bóng rồi mới OCR. UI và model do Google Play services cung cấp, lần đầu cần mạng để tải. Nếu Play services từ chối mở màn quét, app quay về camera thường. |
| Chọn ảnh | [image_picker](https://pub.dev/packages/image_picker) 1.2.4 | Lấy ảnh từ thư viện, camera dự phòng, khôi phục ảnh khi Android tạo lại Activity. |
| Mã nguồn plugin | GitHub [flutter-ml/google_ml_kit_flutter](https://github.com/flutter-ml/google_ml_kit_flutter), giấy phép MIT | Cầu nối Flutter → ML Kit native của Google. |
| Hiểu hóa đơn | Nhóm tự viết bằng Dart: [receipt_layout.dart](../../lib/features/receipts/domain/receipt_layout.dart), [receipt_parser.dart](../../lib/features/receipts/domain/receipt_parser.dart) | Dựng hàng/cột từ tọa độ, phân vai nhãn tiếng Việt, kiểm tra số học, chọn tổng tiền, ngày lập, hạn thanh toán, tên quán. Có test đơn vị. |

**API và AI.** Không gọi API OCR hay AI trên cloud. Phần AI là mô hình ML Kit chạy trên máy. Ảnh hóa đơn không rời điện thoại; chỉ số liệu đã xác nhận và mã nhận diện nguồn đi tới API NestJS của nhóm để đối soát và ghi sổ.

**Đã cân nhắc và không dùng.** HoVDuc/OCR-invoice (Gemini API hoặc PaddleOCR + LayoutXLM), bmd1905/vietnamese-ocr (PaddleOCR + VietOCR), invoice2data (mẫu regex theo từng bên phát hành, chủ yếu PDF), docket (cần LLM), docling (chuyển tài liệu sang Markdown/JSON) và hai dự án Streamlit/FastAPI cá nhân. Tất cả chạy bằng Python trên server: muốn dùng phải gửi ảnh lên máy chủ, trái với thiết kế OCR offline. Ý tưởng tham khảo đã đưa vào parser: nhiều mẫu nhãn cho một trường, ghi dòng nguồn và tự bỏ điền khi chưa chắc chắn. Nếu sau này cần thêm AI API, hướng hợp lý là gọi Gemini từ backend (giữ key trên server) chỉ khi parser không chắc, và người dùng phải đồng ý gửi ảnh.

**Quy tắc đọc mới.**

- Tổng tiền: nhãn thanh toán cuối (`Thanh toán`, `Tiền thanh toán`, `Khách cần/phải trả`, `Cần thanh toán`, `Tổng số tiền thanh toán`) xếp trên tổng chung (`Tổng tiền`, `Tổng cộng`, `Tổng:`). Nếu hai số khác nhau, tổng chung được xem là tiền trước điều chỉnh. Chỉ tự điền khi phép trừ giảm giá hoặc cộng thuế/phí khớp; không đọc được khoản điều chỉnh thì báo mâu thuẫn để người dùng chọn.
- Nhãn bị OCR đọc sai một ký tự nhìn giống (`tlền`, `T0NG`, `eong`) được sửa trước khi phân vai. Chỉ sửa khi kết quả là từ trong bộ nhãn.
- Số tiền: `9O.000` → 90.000, `90k` / `1,5K` → 90.000 / 1.500, `Tổng:90.000đ` dính liền vẫn đọc được. Giờ dạng `12:30` không bị đọc thành tiền.
- Ngày: thêm `Ngày 24 tháng 03 năm 2024`, `24 / 03 / 2024` và giờ `12h30`. Kết quả luôn là `YYYY-MM-DD`. Hóa đơn VND đọc ngày/tháng; ngày không hợp lệ theo ngày/tháng (ví dụ `03/24/2024`) chỉ hiện để xác nhận. Hóa đơn ngoại tệ có cả hai phần ≤ 12 cũng phải xác nhận.
- Hạn thanh toán (`Hạn thanh toán`, `Hạn đóng/nộp tiền`, `Thanh toán trước ngày`, `Due date`) là trường riêng `dueDates` / `suggestedDueDate`, hiện trên form để tham khảo và **không** dùng làm ngày ghi sổ.
- Tên quán: bỏ qua dòng logo/ký hiệu khi tính vị trí đầu bill, loại `ĐC:` và lời chào.

## Kết quả đo trên ảnh hóa đơn (22/12/2026)

Chạy ML Kit trên máy ảo Android với 126 ảnh công khai, chấm điểm được 124 ảnh (bộ dữ liệu nghiên cứu và ảnh web): bill quán/siêu thị, hóa đơn GTGT, thông báo điện nước, hóa đơn viết tay. Đáp án do người đọc ảnh ghi lại. **Điền sai** nghĩa là form tự điền một số khác đáp án.

| Tổng tiền | Tự điền đúng | Điền sai |
| --- | --- | --- |
| Ảnh parser chưa từng được chỉnh theo, lần chạy đầu | **41/61 (67%)** | 0 |
| Cả hai bộ sau khi sửa | 96/107 (90%) | 0 |
| Parser trước lượt sửa, cùng hai bộ | 50/107 (47%) | 1 |

- Con số nên dùng khi nói về hóa đơn mới là **khoảng 67%**. Mức 90% đo trên chính các ảnh đã dùng để sửa quy tắc nên cao hơn thực tế.
- Phần còn lại để trống hoặc hiện ứng viên cho người dùng chọn. 17 ảnh không có tổng đọc được đều được để trống đúng.
- Theo loại trong bộ 82 ảnh, sau khi sửa: bill quán/siêu thị 39/40, hóa đơn GTGT 19/20, điện nước 2/6, viết tay 0/2.
- Ngày (sau khi sửa): 98/111 đúng, 1 sai do OCR đọc `01/08` thành `01/06`. Giờ: 55 đúng, 0 sai.
- Hạn thanh toán: chỉ 3 ảnh có trường này, đọc được 1. Mẫu quá ít để kết luận. Không ảnh nào bị gán hạn sai.
- Tên cửa hàng là phần yếu nhất: 74 đúng, 27 sai trên 114 ảnh có tên, chủ yếu do OCR đọc sai chữ logo. Người dùng cần xem lại trường này.
- Lỗi còn lại: ảnh mờ, chữ viết tay, tổng chia hai cột, hàng tổng bị tách.

**Đã thử giao diện trên máy ảo**, form thật với sổ giả trong bộ nhớ: chọn ảnh từ thư viện, đổi ảnh, hiện hạn thanh toán, đối soát rồi lưu, Document Scanner chụp xong và hủy giữa chừng. Lần đầu mở Document Scanner, Google Play services báo `Something went wrong` khi tải module; bấm Cancel thì màn quét mở được. Nếu module không tải được, plugin trả về giống như người dùng hủy nên app **không** tự chuyển sang camera thường; khi đó dùng **Chọn ảnh từ thư viện**. Trước buổi demo nên mở nút Chụp một lần khi có mạng.

## Phạm vi và điểm xuất phát

- Dùng **bản gộp Flutter + NestJS/Prisma/PostgreSQL đang mở trong IDE**, chốt mốc tham chiếu `5fa03bd`. Trang chủ, Hũ và Dòng tiền đọc chung một sổ. Bản `C:\dev\finai` là demo SQLite riêng. Các bước backend trong tài liệu này nhắm vào bản gộp.
- Cả Trang chủ và Dòng tiền mở [ExpenseSheet](../../lib/features/dashboard/presentation/widgets/expense_sheet.dart). Form đã có nội dung, tiền VND, ghi chú, danh mục, nguồn trừ tiền và mã yêu cầu. Ngày giờ đang lấy khi mở form. Dùng lại [ExpenseDraft và ExpenseWriter](../../lib/features/dashboard/domain/dashboard_repository.dart) cùng [RemoteFinanceRepository](../../lib/features/finance/data/remote_finance_repository.dart) khi nối luồng mới.
- [Native Inbox](bank_notifications_handover.md) đang nhận, phân tích và hiển thị thông báo ngân hàng. Bước xác nhận thông báo để ghi hoặc ghép vào sổ tài chính là phần triển khai mới. Mã chống lặp sự kiện Android hiện tại thuộc Inbox, còn chống ghi trùng vào sổ phải thực hiện ở backend. Luồng ngân hàng giai đoạn này có người dùng kiểm tra và xác nhận.
- Bản đầu hỗ trợ Android, một ảnh, một hóa đơn VND và khoản thanh toán một lần. Ưu tiên bill quán ăn, siêu thị và ảnh hóa đơn điện tử. Trả nhiều đợt, đặt cọc, hoàn tiền, ngoại tệ, PDF và nhiều trang cần nhập hoặc xử lý riêng.
- OCR xử lý tại thiết bị. Ảnh được dùng tạm để kiểm tra, backend nhận thông tin đã xác nhận và mã nhận diện nguồn. Giai đoạn này liên kết metadata của hóa đơn với giao dịch. Lưu ảnh dài hạn để mở lại là chức năng riêng.
- Hướng dẫn môi trường xem [bản gộp FinAI](../integration/finai_progress_demo.md) và [PostgreSQL local](../integration/postgresql_local.md). Dùng backend và fixture dành cho kiểm thử khi kiểm tra ghi tiền.

## Luồng người dùng

**Thêm khoản chi → Quét hóa đơn → Chụp ảnh hoặc chọn ảnh → Kiểm tra bản nháp → Đối soát → Ghép hoặc tạo khoản chi.**

1. Trên form chung, mở camera hoặc thư viện. Cho xem ảnh, chụp lại và quay về nhập tay. Hủy hoặc lỗi OCR giữ lại dữ liệu người dùng đã nhập. Khi chụp lại hoặc rời form, kết quả quét cũ trả về muộn phải được bỏ qua.
2. Hiện **tổng thanh toán, ngày lập, giờ nếu có và tên cửa hàng nếu đọc được**. Kèm dòng gốc hoặc vùng ảnh để kiểm tra. Mỗi trường có trạng thái `Điền sẵn`, `Cần chọn` hoặc `Không tìm thấy`. Tên quán có thể dùng làm nội dung gợi ý. Người dùng kiểm tra số tiền và ngày, sửa nội dung hoặc ghi chú, chọn danh mục và nguồn trừ tiền khi tạo khoản mới.
3. Đối soát lại bằng **số tiền và ngày người dùng đã xác nhận**. Nếu họ sửa một trong hai trường, tính lại danh sách ứng viên trước khi cho lưu. Hiện số tiền, ngày giờ, mô tả và nguồn của từng kết quả.
4. Chọn hành động theo bảng dưới. Khi ghi tiền, dùng kiểm tra số dư và trạng thái hũ của luồng tài chính hiện tại.

| Kết quả | Hành động và hiệu ứng |
| --- | --- |
| Khoản chi đã có | **Ghép giao dịch**. Thêm liên kết nguồn vào giao dịch cũ. Giữ nguyên số tiền, ngày giao dịch và hũ. Số dư, tổng chi và tiền trong hũ giữ nguyên. |
| Thông báo trừ tiền đang chờ | Dùng thông báo đã chọn, chọn nguồn trừ tiền và xác nhận. Backend ghi **một** khoản chi có liên kết cả hóa đơn lẫn sự kiện ngân hàng. |
| Có nhiều ứng viên | Người dùng xem bằng chứng để chọn đúng giao dịch hoặc xác nhận đây là lần mua riêng. |
| Chưa có ứng viên | **Tạo khoản chi** sau xác nhận. Khi thông báo ngân hàng đến sau, Inbox dùng cùng cơ chế đối soát để tìm lại khoản đã ghi. |

Ngày lập hóa đơn và thời điểm tiền bị trừ là hai dữ kiện riêng. Hóa đơn lập ngày 24, thanh toán ngày 25 thì lúc ghép giữ ngày 24 trên nguồn hóa đơn và ngày 25 trên giao dịch. Nếu hóa đơn chỉ có ngày, giữ độ chính xác tới ngày. Nếu `ExpenseDraft.occurredAt` cần đủ giờ để tạo giao dịch, cho người dùng chọn hoặc xác nhận giờ trên form. Giờ nhận thông báo là thông tin tham khảo khi thiếu giờ giao dịch. Chia ngày đối soát theo UTC+7, truyền thời điểm giao dịch qua API theo hợp đồng hiện tại.

## Bộ phân tích hóa đơn

Dùng [image_picker](https://pub.dev/packages/image_picker) và [ML Kit Text Recognition Latin](https://developers.google.com/ml-kit/vision/text-recognition/v2/android). Thử model đóng gói trên Android để lần OCR đầu có thể chạy offline. ML Kit [hỗ trợ tiếng Việt](https://developers.google.com/ml-kit/vision/text-recognition/v2/languages?hl=vi) và trả [vị trí từng vùng chữ](https://developers.google.com/ml-kit/vision/text-recognition/v2). Kiểm tra phiên bản SDK và khả năng khôi phục kết quả chọn ảnh khi Activity bị Android tạo lại.

Viết bộ phân tích thuần Dart nhận danh sách chữ, khối/dòng/từ và tọa độ. Giữ chữ gốc để giải thích kết quả. Chuẩn hóa hoa thường, dấu tiếng Việt và khoảng trắng để so nhãn. Trả ứng viên theo trường, kèm giá trị, vùng ảnh, lý do và dấu hiệu mâu thuẫn. Sau đó form mới chuyển dữ liệu đã xác nhận thành `ExpenseDraft`.

| Bước | Cách xử lý |
| --- | --- |
| Tái dựng bố cục | Gom nhãn và số nằm cùng hàng hoặc gần nhau theo tọa độ và hướng chữ. Nhận ra các hàng món lặp lại, cụm thông tin người bán và vùng tổng kết. Vị trí đầu/cuối trang, cỡ chữ và căn cột là tín hiệu mềm. |
| Tìm ứng viên tiền | Chuẩn hóa số VND nguyên, phân vai trò thành tiền món, tạm tính, thuế, giảm giá, tổng cuối, khách đưa và tiền thừa. Gom cách gọi theo vai trò, gồm `Tổng thanh toán`, `Thực thu`, `Cần thu`, `Tổng sau ưu đãi` và `Amount due`. Dùng nhãn cùng vùng, căn hàng/cột và các dòng cạnh nhau để xếp hạng. |
| Kiểm tra phép tính | Nếu vai trò đủ rõ, kiểm tra `tạm tính − giảm giá + phụ phí/thuế chưa gộp` hoặc `khách đưa − tiền thừa`. Chỉ dùng để củng cố ứng viên thấy trên ảnh. Thuế đã gộp, đặt cọc và các phép tính mâu thuẫn cần xác nhận. |
| Tìm ngày giờ | Nhận dạng định dạng ngày hợp lệ, ghép với giờ gần đó nếu có, xếp hạng theo ngữ cảnh. Phân biệt ngày lập với ngày in, hạn thanh toán và ngày giao dịch ngân hàng. Mẫu thiếu năm hoặc ngày mơ hồ cần kiểm tra. |
| Tìm tên cửa hàng | Ưu tiên trường người bán hoặc cụm tiêu đề phù hợp. Hạ ưu tiên tiêu đề chung, địa chỉ, điện thoại, mã số thuế và nội dung ở khối người mua. |
| Quyết định điền sẵn | Chỉ điền khi có bằng chứng đủ mạnh và ứng viên nổi trội. Dùng trạng thái `Cần chọn` nếu còn nhiều phương án hợp lý, `Không tìm thấy` nếu thiếu thông tin. Độ tin cậy OCR đánh giá khả năng đọc chữ, app vẫn phải đánh giá vai trò của số. |

**Ca mẫu lạ**. Một số `96.000` in ở đầu bill, thiếu nhãn quen thuộc, vẫn có thể được đề xuất khi phần chi tiết ghi tiền hàng `100.000`, giảm giá `4.000` và phần trả tiền ghi khách đưa `120.000`, trả lại `24.000`. Hai phép tính cùng củng cố `96.000`. Nếu ảnh chỉ có các con số rời rạc, hiện các ứng viên trên ảnh hoặc cho nhập tay.

Bổ sung quy tắc theo **kiểu bố cục** sau khi xem lỗi của mẫu thật. Giữ một tập ảnh từ cửa hàng hoặc kiểu bố cục chưa dùng để chỉnh quy tắc. Đo riêng số tiền, ngày lập và tên cửa hàng, đếm số ca điền đúng, điền sai và cần chọn/nhập tay. Nếu còn nhiều ca chữ đọc rõ nhưng bộ phân tích hiểu sai bố cục, thử mô hình hiểu tài liệu như [LayoutLMv3](https://arxiv.org/abs/2204.08387) trên bộ ảnh giữ lại rồi mới quyết định đưa vào app.

## Đối soát và chống ghi trùng

### Tìm ứng viên

- Trong cùng sổ, tìm khoản chi VND có đúng số tiền và cùng ngày Việt Nam. Kiểm tra cả giao dịch đã ghi và sự kiện trừ tiền chưa xử lý trên thiết bị. Giờ giao dịch, nguồn tài khoản, nội dung và mã tham chiếu nếu có giúp xếp hạng.
- Cho mở rộng tìm thủ công khi ngày lập và ngày thanh toán khác nhau. Cùng số tiền và cùng ngày là dấu hiệu **nghi trùng**. Hai lần mua cùng giá vẫn có thể được tạo riêng sau khi người dùng kiểm tra.
- Nếu mã nhận diện nguồn đã gắn vào giao dịch, trả giao dịch đó. Ghép hoặc tạo phải dùng ID từ sổ đang mở và xác minh lại dữ liệu trước khi lưu.

### Ba lớp bảo vệ

| Nhóm tình huống | Cơ chế |
| --- | --- |
| Retry cùng lần lưu | Dùng lại `Idempotency-Key` với nội dung yêu cầu đã gửi. Nếu timeout sau commit, retry trả kết quả cũ. Chặn gửi liên tiếp lúc đang lưu. Nếu người dùng sửa form khi lần gửi trước chưa rõ kết quả, tra cứu hoặc thử lại yêu cầu cũ trước khi phát lệnh mới. |
| Cùng nguồn vào nhiều lần | Lưu mã nguồn theo từng sổ. Với ảnh giống hệt file, dùng hash SHA-256. Ảnh chụp lại có hash khác, nên dùng mã số thuế bên bán, ký hiệu và số hóa đơn khi bộ mã này đủ rõ để nhận diện. Trường OCR mơ hồ chỉ làm tín hiệu. Với ngân hàng, dùng ID sự kiện ổn định để chống phát lại. Mã tham chiếu giao dịch chỉ được dùng làm ID mạnh khi biết đủ phạm vi ngân hàng hoặc tài khoản. |
| Hóa đơn và thông báo cùng nói về một lần mua | Liên kết hai nguồn vào một giao dịch. Dùng cùng bước tìm và xác nhận ứng viên ở cả form hóa đơn lẫn Inbox. Khi yêu cầu ghi đến gần nhau, kiểm tra lại dưới khóa của cùng sổ. Nếu có ứng viên mới xuất hiện sau lúc mở form, trả kết quả cần đối soát trước khi tạo khoản thứ hai. |

**Thiết kế backend đề xuất.** Thêm một bảng liên kết nguồn, tạm gọi `finance_transaction_sources`, với `book_id`, `transaction_id`, `source_type`, `source_key` và metadata tối thiểu như ngày lập hoặc mức chính xác của ngày giờ. Ràng buộc duy nhất trên `(book_id, source_type, source_key)` và bảo đảm giao dịch được trỏ tới thuộc cùng sổ. Thêm migration có thể áp dụng trên dữ liệu hiện tại. Gắn nguồn, tạo giao dịch nếu cần và ghi kết quả idempotency trong một transaction. Tái sử dụng luồng khóa sổ và ghi nguyên tử tại [FinanceService](../../backend/src/finance/finance.service.ts) cùng [schema hiện có](../../backend/prisma/schema.prisma). Móc nối Inbox chỉ ack sự kiện sau khi backend xác nhận ghi hoặc ghép thành công.

Chốt hợp đồng API trước khi làm giao diện đối soát. Cần thao tác tìm ứng viên và lệnh xác nhận hai lựa chọn **ghép nguồn** hoặc **tạo khoản kèm nguồn**. Lệnh xác nhận cần trả được giao dịch đã có, giao dịch mới hoặc trạng thái cần đối soát lại. Khoản chi nhập tay vẫn dùng hợp đồng hiện tại.

## Trình tự triển khai

| Mốc | Đầu ra kiểm chứng được | Ước lượng |
| --- | --- | --- |
| A · Ảnh và OCR | Camera, thư viện, xem trước, chụp lại. Xác nhận model Latin chạy trên Android thật khi tắt mạng. | 0,5–1 ngày |
| B · Bản nháp khoản chi | Bộ phân tích Dart, chọn/sửa kết quả, chỉnh ngày giờ, dùng lại form và repository. Lưu thử hóa đơn tháng trước và khoản chi từ hũ. | 1–2 ngày |
| C · Đối soát hai chiều | Migration liên kết nguồn, chống retry/ghi trùng, ghép khoản đã có và nối bước xác nhận thông báo trừ tiền. | 3–5 ngày |
| D · Nghiệm thu | Đo với ảnh đa mẫu, chạy hồi quy, thử API và database thật từ điện thoại. | 1–2 ngày |

Tổng dự kiến **6–10 ngày công**, giả định có Android, backend chạy được và ảnh mẫu đã che thông tin cá nhân. Nếu cần demo sớm, hoàn thành A và B, ưu tiên phần chống trùng ảnh và gợi ý ghép với giao dịch đã ghi của C. Báo rõ mức hoàn thành hai chiều với Inbox.

## Checklist review và nghiệm thu

- [ ] Chụp và chọn ảnh đều hoạt động. Ca hủy, ảnh mờ, xoay, chụp lại, app bị tạo lại và thiếu quyền có đường tiếp tục hoặc nhập tay.
- [ ] Thử khoảng 30 ảnh nhiều mẫu, có nhóm chưa từng dùng để tinh chỉnh. Kiểm tra bill không nhãn, tổng ở đầu bill, bố cục hai cột, nhiều dòng ngày, thuế đã gộp, khách đưa và tiền thừa.
- [ ] Bản nháp cho sửa mọi trường đã điền. Chọn hóa đơn tháng trước ghi đúng tháng. Hóa đơn thiếu giờ có cách xác nhận rõ ràng. Hủy quét giữ dữ liệu đã nhập và số dư.
- [ ] Cùng file quét lại, cùng sự kiện phát lại, bấm Lưu hai lần và timeout sau commit đều dẫn tới một bản ghi.
- [ ] Thử cả **hóa đơn trước → thông báo sau**, **thông báo trước → hóa đơn sau** và hai lần xác nhận gần nhau. Mỗi lần mua chỉ làm thay đổi số dư và hũ một lần.
- [ ] Hai lần mua cùng giá cùng ngày vẫn có thể xác nhận riêng. Nhiều ứng viên hoặc ngày/tiền lệch đưa về xem xét. Ghép hóa đơn với khoản cũ giữ nguyên các số tổng.
- [ ] Thiếu số dư, hũ không dùng được, backend lỗi hoặc mất mạng có thông báo và thử lại. Sau lỗi, kiểm tra cả giao dịch, liên kết nguồn và trạng thái Inbox.
- [ ] Chạy `flutter analyze`, `flutter test`, test backend có liên quan và kiểm tra trên Android với API/PostgreSQL thử. Ghi thiết bị, kết quả, ca đã bỏ qua và lý do. Dùng ảnh, mã tham chiếu và log đã che dữ liệu cá nhân.

## Prompt để đưa vào chat review

```text
Hãy review kế hoạch và thay đổi tính năng quét hóa đơn của FinAI trong
docs/architecture/receipt_ocr_handover.md.

Xác định mốc A, B, C hoặc D đang được làm và đối chiếu code hiện hành với kế hoạch.
Kiểm tra luồng từ ExpenseSheet, bộ phân tích Dart, repository/API, lưu tài chính
và bước ack Native Inbox trong phạm vi đã triển khai.

Ưu tiên tìm các lỗi sau
1. Chọn nhầm tổng tiền hoặc ngày lập khi mẫu lạ, ảnh mờ hay giá trị mâu thuẫn.
2. Tạo hai khoản chi do retry, quét lại, thông báo phát lại hoặc đến khác thứ tự.
3. Ghép nhầm hai lần mua cùng giá cùng ngày, hoặc cập nhật số dư khi chỉ ghép.
4. Thiếu transaction, khóa sổ, ràng buộc theo sổ hoặc ack trước khi commit.
5. Hồi quy nhập tay, nguồn chi từ hũ, tổng tháng và dữ liệu cũ.

Trả phát hiện theo mức độ, kèm đường dẫn và dòng code, cách tái hiện,
hậu quả và sửa nhỏ nhất. Tách trạng thái đã có, phần đề xuất, phần đã test
và phần còn thiếu bằng chứng. Lượt này review trước, chờ yêu cầu riêng để sửa.
```

## Tài liệu tham khảo và nhật ký

- Mẫu luồng xem lại rồi ghép hoặc tạo khoản mới. [QuickBooks](https://quickbooks.intuit.com/learn-support/en-uk/help-article/import-transactions/upload-receipts-bills-quickbooks-online/L862MmZHn_GB_en_GB).
- Điều kiện ghép hóa đơn với khoản thanh toán và xử lý khi nhiều khả năng. [Expensify](https://help.expensify.com/articles/expensify-classic/expenses/How-to-prevent-duplicate-expenses) · [Zoho Expense](https://www.zoho.com/us/expense/kb/admin/expenses/detect-duplicates/).
- Tham khảo mô hình phân vai cho các số trên hóa đơn sau OCR. [CORD](https://github.com/clovaai/cord).

| Ngày | Mốc và quyết định | Kết quả hoặc việc tiếp theo |
| --- | --- | --- |
| 26/11/2026 | Đề xuất OCR trên thiết bị và dùng lại form khoản chi. | Đã xác định hai bản dự án và điểm nối form. |
| 26/11/2026 | Bổ sung phân tích mẫu lạ, đối soát hai chiều và checklist review cho bản gộp. | Kế hoạch sẵn sàng để review. Bắt đầu từ mốc A khi triển khai. |
| 26/11/2026 | Triển khai mốc A–C trên bản gộp. | APK, parser, widget và đối soát PostgreSQL đã qua kiểm tra. Nghiệm thu Android và đo độ chính xác trên ảnh thật thuộc mốc D. |
| 22/12/2026 | Thêm ML Kit Document Scanner cho nút Chụp, mở rộng parser (thứ bậc nhãn tổng, sửa nhãn OCR, `k`, ngày dạng chữ, hạn thanh toán riêng). | 324 test Flutter đạt, gồm 9 test parser và 1 test form mới. Chưa thử Document Scanner trên điện thoại thật. Build Gradle cần thư mục không dấu (`Máy tính` bị Android Gradle Plugin từ chối). |
| 22/12/2026 | Đo trên 126 ảnh, sửa parser theo lỗi thật (nhãn mất dấu, tổng ba cột của hóa đơn GTGT, ô hạn thanh toán, ngày/giờ dính chữ), cố định ngày trên form thành `dd/MM/yyyy`. | 334 test Flutter đạt, 25 bỏ qua (cần API/DB riêng). Thêm 10 test từ dòng OCR thật, gồm các ca không được tự điền. Còn lại: camera trên điện thoại thật, OCR khi tắt mạng, thêm mẫu điện nước. |
| 22/12/2026 | Chạy app chính trên máy ảo với NestJS và PostgreSQL 18 thử riêng, dữ liệu mẫu, đủ 6 migration. | Quét bill 94.000 ₫, ghi sổ: số dư 7.850.000 → 7.756.000 ₫, vào đúng tháng 8/2020. Quét lại cùng ảnh báo **Nguồn này đã được ghi**, số dư giữ nguyên. |
| 23/12/2026 | Ghép phần OCR của Thịnh vào bản TV2/TV3: parser, bố cục, Document Scanner, hạn thanh toán, bộ ảnh mẫu. Giữ `printedTotal`/`paidAmount`, `rawText`, thẻ xem lại trong Chat và bản nháp ngân hàng. | Phân tích tĩnh toàn dự án (Dart 3.13.5, mã nguồn Flutter 3.50.3) 0 lỗi, 42 thông báo `deprecated` như trước khi ghép. 38 test parser đạt. Chưa chạy widget test, chưa build APK và chưa đo lại 126 ảnh trên bản ghép. |

Sau mỗi mốc, thêm một dòng với phiên bản hoặc file liên quan, kết quả kiểm tra và việc còn lại.
