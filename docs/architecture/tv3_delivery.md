# Đọc và phân loại thông báo ngân hàng · 23/12/2026, buổi tối

- Lần mở đầu sau khi cài: app hỏi quyền hiện thông báo, rồi giới thiệu quyền đọc thông báo và mở đúng công tắc của FinAI (Android 11 trở lên). Android không cho app tự bật quyền này.
- Khoản chi từ thông báo được đoán danh mục trong `bank_category.dart`, lưu cùng bản nháp và sửa được. Vẫn cần người dùng xác nhận mới ghi vào sổ. Khoản thu còn chờ API của TV1.
- Lỗi đã sửa: lời nhắn có chữ "hoàn tiền", "voucher" làm mất giao dịch; lời nhắn có "nhận tiền" hoặc số tiền làm app không đọc được; chưa đọc "- VND 35,000", "SDC", "Số dư cuối", "Nội dung giao dịch"; thiếu tên app như VPBank NEO, Agribank Plus, MyVIB; 200 thông báo cũ chặn thông báo mới; dịch vụ đọc bị Android ngắt không tự nối lại khi mở app.
- Mẫu thông báo dùng trong test là tự soạn, trừ mẫu TPBank đã che. Tên app mới thêm chưa đối chiếu trên máy thật.

# Cài đặt thông báo trong Hồ sơ · 23/12/2026

- Chạm ảnh đại diện ở góc trên Trang chủ mở Hồ sơ, có sẵn ba công tắc: thông báo FinAI, đọc thông báo ngân hàng, nhắc việc đúng giờ. Hồ sơ vẫn là dữ liệu mẫu, chưa có đăng nhập.
- Lần mở đầu sau khi cài, app hỏi quyền thông báo một lần (Android 13 trở lên). Quyền đọc thông báo ngân hàng phải bật trong Cài đặt Android, app chỉ mở được đúng trang.

# Home Widget có ảnh nền theo tình huống · 23/12/2026

Dương mở lại phạm vi Home Widget. Widget mặc định 2×2, kéo rộng được ra 3×2 hoặc 4×2, hiện ảnh nền, câu vui, chi hôm nay, việc tiếp theo kèm giờ.

| Tình huống | Ảnh trong `res/drawable-nodpi` |
| --- | --- |
| Tiền vào trong 2 giờ gần nhất | `widget_luong_ve` |
| Tiền ra trong 2 giờ gần nhất | `widget_tieu_tien` |
| Từ 6h đến 22h, chưa ghi khoản chi danh mục Ăn uống nào từ 6h sáng | `widget_het_tien`, chiếm khoảng nửa số lượt đổi ngẫu nhiên |
| Việc bắt đầu trong 1 giờ tới | `widget_nhac_viec` |
| Từ 3 việc chưa xong hôm nay | `widget_nhieu_viec` |
| Sau 18 giờ, xong hết việc | `widget_het_viec` |
| Sau 18 giờ, chưa ghi khoản chi | `widget_tiet_kiem` |
| Cuối tuần không có việc | `widget_ngay_nghi` |
| Ít việc hoặc không có việc | `widget_chill` |
| Chưa có dữ liệu hôm nay | `widget_nhac_viec` với câu mời mở app |

- Khi nhiều tình huống thường cùng đúng, ảnh và câu được chọn ngẫu nhiên, đổi theo khung 30 phút. Android có thể làm mới trễ hơn khi máy tiết kiệm pin. Sửa câu chữ trong `WidgetMood.kt`.
- Chiều tiền lấy từ giao dịch mới nhất của sổ và từ thông báo ngân hàng đã qua bộ lọc của `TV3NotificationListener`. Nhờ vậy ảnh đổi được cả khi Flutter chưa chạy. Widget chỉ lưu chiều tiền và giờ, không lưu nội dung hay số tiền của thông báo. Số chi hôm nay vẫn chỉ lấy từ sổ.
- Dữ liệu mẫu lưu trên backend (`isDemo` và `isPersistent`) vẫn lên widget. Dữ liệu giả lúc mất backend thì không.
- Tải lỗi không còn ghi đè số đúng trước đó. Android giữ số cũ trong cùng ngày.
- Khổ 3×2 dùng `finai_home_widget_medium.xml`, 2×2 dùng `finai_home_widget_small.xml`, khổ dẹt dùng `finai_home_widget.xml`. Khổ 2×2 thấp bỏ dòng công việc.
- Đã chạy: biên dịch `WidgetMood.kt`, `FinAiHomeWidget.kt` với khai báo Android tối giản, 32 kiểm tra chọn ảnh và nhận chiều tiền, phân tích Dart 0 lỗi, `home_widget_sync_test.dart` 2 ca đạt qua lớp thay thế `flutter_test`. Chưa build APK và chưa xem trên launcher thật.

# Bàn giao TV3 · 23/12/2026 (Claude tiếp quản)

Kiểm kê trên máy `duongpv`, nhánh `Duong`, HEAD `5fa03bd` trùng `origin/Duong`. Không reset, stash, commit hoặc push. Không đọc `.env` và không chạm Home Widget. Đối chiếu Git index với thời gian sửa tệp cho thấy 42 tệp đã theo dõi bị sửa và 55 tệp chưa theo dõi. Phần chưa theo dõi gồm `backend/src/assistant/*`, ba migration tài chính từ 26/11, `planning.rules.ts`, `serve-tv3-qa.mjs`, OCR, `VoiceSession.kt` và `TV3SpeechInput.kt`. Cần sao lưu cả thư mục trước khi chuyển máy. Chưa chạy được `git status` trực tiếp vì cầu nối shell tới máy bị ngắt.

## Lỗi đã sửa

| Lỗi | Sửa | Tệp |
| --- | --- | --- |
| Ghi chi từ hũ bỏ qua tiền chuyển giữa hũ. Hũ nhận tiền bị từ chối chi, hũ đã chuyển đi vẫn chi vượt và có thể âm. | `createExpense` dùng `allocated + adjusted - spent`, cùng công thức với `sources()`, `transfer()` và `confirmPlanned()`. | `backend/src/finance/finance.service.ts`, test mới `finance.expense.spec.ts` |
| Tạo công việc không chống trùng. Mất phản hồi sau khi máy chủ lưu rồi bấm lưu lại sẽ tạo hai việc. | `POST /tasks` nhận header `Idempotency-Key` dạng UUID và dùng làm ID. Gửi lại cùng nội dung trả bản đã lưu. Khác nội dung trả 409. Việc đã xóa trả 409, không hồi sinh. Không gửi header thì giữ hành vi cũ. Flutter giữ một khóa cho mỗi lần mở form và dùng lại khi thử lại, đổi khóa sau khi lưu thành công hoặc mở form mới. | `backend/src/tasks/tasks.service.ts`, `tasks.controller.ts`, test mới `tasks-create-idempotency.spec.ts`; `lib/core/utils/request_id.dart`, `task_draft.dart`, `task_remote_datasource.dart`, `task_create_controller.dart`, test `task_remote_datasource_test.dart`, test mới `task_create_controller_test.dart` |
| Nhãn trợ lý sai khi `/assistant/status` lỗi lúc mở app. App coi là AI thật, hiện “AI qua FinAI” và không kiểm tra lại. Backend thiếu khóa thì mọi câu trả lời lỗi. | Status lỗi thì dùng mô phỏng có nhãn “Chế độ mô phỏng”, kiểm tra lại sau 15 giây và khi app quay lại tiền cảnh. Khi biết có AI, đổi nguồn trả lời mà giữ hội thoại. | `lib/dev/main_tasks_day_demo.dart` |

Hợp đồng mới cho TV4 và nhóm: `POST /api/tasks` với `Idempotency-Key: <uuid v4>`. Lặp lại cùng body → 201 cùng `id`. Cùng khóa khác body → 409. Khóa không phải UUID → 400. Khóa của việc đã xóa → 409.

## Bằng chứng

**Tự động, chạy được (Linux, Node 22.23, bản sao backend, `npm install` vì lock file không khớp `npm ci`):**

- Trước khi sửa: `nest build` thành công, `vitest run src/assistant src/tasks src/finance` 94/94 đạt.
- Ca hồi quy `finance.expense.spec.ts` trên mã chưa sửa: 2/3 trượt đúng như lỗi mô tả. Sau khi sửa: đạt.
- Sau khi sửa: `nest build` thành công. `vitest run src/assistant src/tasks src/finance` 103/103 đạt. Toàn bộ `vitest run` 107/107 đạt. `vitest run --config ./vitest.config.e2e.ts` 45/45 đạt.
- PostgreSQL 18 thật (embedded, áp toàn bộ migration, chạy `dist` qua HTTP prefix `/api`): 14/14 kiểm tra đạt. Gồm tạo công việc gửi lại tuần tự và song song chỉ có một dòng, 409 khi khác nội dung, 400 khi khóa sai, 409 sau khi xóa, không header vẫn tạo như cũ. Chuyển 50.000 đ từ hũ A sang B, chi 40.000 đ từ B được ghi, chi 80.000 đ từ A bị từ chối, không hũ nào âm, gửi lại cùng khóa khoản chi không ghi thêm.

**Chưa kiểm chứng:**

- Flutter (cập nhật chiều 23/12): đã phân tích tĩnh toàn dự án bằng Dart 3.13.5 với mã nguồn Flutter 3.50.3, 0 lỗi và 42 thông báo `deprecated` đã có từ trước. 264 unit test thuần Dart đạt, gồm test chống trùng Công việc. Chạy qua lớp thay thế cho `flutter_test`, nên chưa thay cho `flutter test`. Chưa chạy được widget test và `home_widget_sync_test.dart`. Trên máy nhóm chạy `flutter pub get`, `flutter analyze` rồi `flutter test`.
- OCR của Thịnh đã được ghép, xem `receipt_ocr_handover.md`.
- Máy ảo, điện thoại, `adb`, Gemini thật, APK mới: chưa chạy đợt này. APK cũ tại `build/app/outputs/flutter-apk/app-debug.apk` build trước các sửa đổi trên, cần build lại với `FINAI_TV3_QA_APK=1` và `--dart-define=TASKS_API_BASE_URL=http://127.0.0.1:3313/api`.
- `test/integration/tv3_bank_retry_real_test.dart`: logic đọc lại thấy đúng, chưa chạy lại.

## Còn mở

- Giọng nói (23/12): Dương yêu cầu bỏ cụm gọi Hey FinAI. Chạm micro trong Chat, nói xong app tự gửi, đọc câu trả lời rồi nghe thêm một lượt. Im lặng thì tắt micro. Micro bận thì thử lại 3 lần. Chưa thử giọng thật.
- Bản nháp ngân hàng gặp 409 khi lưu sẽ kẹt ở `saving`.
- `serve-tv3-qa.mjs` chỉ xóa database QA khi gọi `/__qa/stop`. Ctrl+C để lại database `finai_tv3_qa_*`.
- `overview` trả ngân sách 0 khi chưa đặt, `planning` trả null.
- Hũ khóa vẫn ghi chi được, chỉ chặn chuyển đi. Cần nhóm xác nhận.
- TV1 vẫn chưa có API ghi thu trực tiếp có idempotency và API sửa/xóa giao dịch thật.

## TV4 thêm vào danh sách

1. Tạo công việc, tắt mạng hoặc dừng backend ngay sau khi bấm Lưu, bật lại rồi bấm Lưu lần nữa trên cùng form. Kiểm tra danh sách chỉ có một việc.
2. Mở Chat khi backend QA chưa chạy hoặc chưa `adb reverse`. Kiểm tra nhãn “Chế độ mô phỏng”. Bật backend có Gemini, chờ khoảng 15 giây hoặc đưa app xuống nền rồi mở lại. Kiểm tra nhãn đổi sang “Gemini qua FinAI” và tin nhắn cũ còn.
3. Chuyển tiền giữa hai hũ, ghi chi từ hũ nhận bằng tiền vừa chuyển, rồi thử chi vượt ở hũ nguồn. Đối chiếu Trang chủ, Hũ và Dòng tiền.

# Bàn giao TV3 · 19/12/2026

## Trợ lý và giọng nói

- Sửa ký tự thừa sau khai báo _assistant ở lib/main.dart. Flutter gửi tối đa sáu tin gần nhất trong phiên Chat đến POST /api/assistant/reply. GET /api/assistant/status chọn Gemini, OpenAI hoặc mô phỏng có nhãn. Đặt GEMINI_API_KEY và tùy chọn GEMINI_MODEL tại backend. OPENAI_API_KEY và OPENAI_MODEL là phương án dự phòng khi không cấu hình Gemini. Giới hạn gọi nhà cung cấp 25 giây. Phiên nằm trong bộ nhớ.
- backend/src/assistant/assistant.service.ts dùng TasksService, assistantTotals và planning của FinanceService. backend/src/finance/finance.service.ts cho phép bỏ khởi tạo sổ khi AI đọc. Chi theo hũ dùng ngày Việt Nam hoặc kỳ chọn tối đa 32 ngày. Ngân sách và dự báo lấy tháng chứa ngày đầu kỳ. Công cụ chỉ đọc. Yêu cầu ghi được hướng dẫn qua biểu mẫu, OCR vẫn có bước xem và xác nhận.
- lib/dev/main_tasks_day_demo.dart, lib/app/router/app_shell.dart, lib/features/assistant/presentation/assistant_page.dart và AndroidManifest.xml, MainActivity.kt, VoiceSession.kt nối kênh finai/voice. Bật Hey FinAI khi mở Chat, hoặc dùng mic. Android SpeechRecognizer vi-VN nhận từng lượt, kết quả tạm tùy dịch vụ. Đọc bằng TextToSpeech sau khi hủy mic. Dừng, chuyển tab hoặc đưa app xuống nền kết thúc phiên. Đây là nhận dạng lặp ở tiền cảnh, có thể cần mạng và có khoảng nghỉ giữa các lượt.
- TV1 chưa có API ghi thu trực tiếp với Idempotency-Key và phát lại kết quả. Bản nháp thu hỗ trợ xem, sửa và bỏ qua. Xác nhận khoản dự kiến chỉ dùng cho TV2. Không có thay đổi Home Widget.

## Kiểm chứng đợt này

- APK cuối tại build/app/outputs/flutter-apk/app-debug.apk. Flutter 3.50.3, Android SDK 36, FINAI_TV3_QA_APK=1, flutter pub get --offline rồi flutter build apk --debug --no-pub -t lib/main.dart --dart-define=TASKS_API_BASE_URL=http://127.0.0.1:3313/api --android-skip-build-dependency-validation thành công. Dùng cờ bỏ kiểm tra phiên bản vì SDK mới cảnh báo Gradle và từ chối phiên bản plugin hiện tại. Đã hoàn lại pubspec.lock của nhóm. flutter analyze --no-pub trên SDK mới trả 42 thông báo info, gồm cảnh báo material.dart đã cũ. SDK 3.47.7 trong Temp thiếu tệp sau vòng test đầu.

- Trong backend, node node_modules/@nestjs/cli/bin/nest.js build và node node_modules/vitest/vitest.mjs run src/assistant src/tasks src/finance đạt 94 test.
- Gọi Gemini thật qua AssistantService với fixture. Hôm nay 42.000 đ, hỏi tiếp hũ Ăn uống 12.000 đ, khoảng UTC từ 18/12 17h đến 19/12 17h. Lần khác dùng adapter đọc HTTP QA, Gemini khớp chi 17.000 đ, ngân sách chưa có và dự báo 895.500 đ. Đây là thử nghiệm backend.
- Flutter 3.47.7 chạy flutter test --no-pub test/unit/features/assistant test/unit/features/tasks test/unit/features/native_inbox test/widget/features/assistant test/widget/features/native_inbox test/widget/features/tasks đạt 281 test trước lần sửa lint cuối. test/widget/features/assistant/assistant_page_test.dart giả lập kênh Android, kiểm tra gọi riêng, gọi liền, gửi một lần, đọc rồi nghe tiếp và Dừng. Inbox dùng fixture, gồm sự kiện pending/live, bản nháp và retry.
- node backend/scripts/serve-tv3-qa.mjs mở PostgreSQL QA riêng và API 3313. flutter test --no-pub --dart-define=TV3_QA_API_BASE_URL=http://127.0.0.1:3313/api test/integration/tv3_bank_retry_real_test.dart chạy riêng gặp 503 do thiếu timezonesets/Default. Đã khôi phục tệp PostgreSQL 18.7, API trả 200. Windows Application Control chặn flutter_tester.exe SDK 3.50.3 khi chạy lại. Kiểm tra HTTP trực tiếp POST expenses bỏ phản hồi 201, gửi đồng thời hai retry cùng bank:<sourceKey> và body, cùng kết quả và chỉ một dòng trên overview.
- adb devices -l trống. Chưa chạy trên máy thật hoặc máy ảo đợt này. TV4 chạy adb reverse tcp:3313 tcp:3313, dùng backend QA có cấu hình Gemini qua biến môi trường. Kiểm tra quyền mic, từ chối, thiếu nhận dạng và giọng Việt. Bật Hey FinAI, nói “Hey FinAI, hôm nay tôi chi bao nhiêu?”, quan sát chữ từng phần và một lần gửi. Kiểm tra mic im khi đọc, hỏi tiếp “Còn hũ Ăn uống?”, Dừng khi nghe, trả lời và đọc. Thử mất mạng, sửa bản chép, Thử lại, chuyển tab và về Home. Thử thông báo đã che khi ứng dụng đóng, kiểm tra bản nháp duy nhất, sửa, bỏ qua, xác nhận QA và nhắc việc trên thiết bị.

# Lịch sử bàn giao · 27/11/2026

Nhánh `Duong` sạch lúc bắt đầu. Điểm chạy chính là `lib/main.dart`. Dùng APK cập nhật và backend thử nghiệm có dữ liệu được phép kiểm tra. Các kiểm thử trong tài liệu này không yêu cầu reset cơ sở dữ liệu hoặc tạo giao dịch với ngân hàng.

## Native Inbox và bản nháp

- Flutter lấy cả sự kiện đang chờ và sự kiện trực tiếp từ Android. Parser đưa thông báo đã nhận diện vào bảng `bank_drafts` của SQLite Native. Migration TV3 v2 → v3 thêm bảng và giữ hàng Inbox, tombstone và lịch nhắc hiện có. ACK diễn ra sau khi giao dịch SQLite commit. Thông báo chưa phân tích được vẫn nằm trong Inbox để người dùng đối chiếu hoặc bỏ qua.
- Bản nháp có thể xem, sửa tiêu đề, số tiền, ghi chú và thời điểm, hoặc bỏ qua. Ghi chú lấy từ mô tả đã che dữ liệu theo parser nếu nội dung vừa giới hạn của TV1. Khi parser thiếu giờ, bản nháp hiển thị giờ thông báo và cho phép sửa. Người dùng bật Hiện nội dung để xem số tiền trước khi xác nhận.
- Khoản chi dùng `ExpenseDraft` và `ExpenseWriter.recordExpense` → `POST /finance/expenses`. TV3 dùng danh mục Khác và nguồn tiền chưa phân bổ. API TV1 kiểm tra số dư nguồn. Mã yêu cầu là `bank:<sourceKey>` (ID của sự kiện với bản cũ thiếu khóa nguồn). Mỗi lần xác nhận lưu nội dung bất biến ở trạng thái `saving` trước khi gọi API. Nếu kết quả chưa rõ, Thử lưu lại gửi đúng nội dung và khóa cũ. Khi API từ chối bằng 400, mục trở lại trạng thái có thể sửa. Trạng thái đã lưu hoặc bỏ qua giữ khóa để chống giao lại.
- **Khoản thu đang phụ thuộc TV1.** Nhánh hiện tại chưa có port ghi thu và endpoint ghi thu trả kết quả idempotent cho cùng khóa nguồn. `ExpenseDraft` là đầu vào ghi chi. Hàng chờ TV3 lưu được bản nháp thu để xem, sửa hoặc bỏ qua. TV1 cần thống nhất hợp đồng cho chiều thu và hành vi retry sau commit trước khi bật nút xác nhận khoản thu.
- Bằng chứng hai thông báo TPBank thật thuộc bản trước, ghi trong [bàn giao nhận thông báo](bank_notifications_handover.md). Cần nghiệm thu riêng hiển thị và xác nhận lưu của bản này.

## Trợ lý

- `FakeAssistantService` tiếp tục dùng `TaskReader`. Trong app chính, truy vấn tổng chi và số dư dùng `DashboardReader` của `RemoteFinanceRepository`. Nhãn Chế độ mô phỏng nói về cách sinh câu trả lời. Khi tài chính lỗi hoặc chỉ có dữ liệu demo, chat báo lỗi và có Thử lại.
- Tổng chi dùng khoảng đang chọn ở Công việc. Câu hỏi có “hôm nay” dùng ngày địa phương. Khoảng bắt đầu bao gồm đầu khoảng và loại cuối khoảng. Khoảng qua tháng đọc từng tháng và chỉ cộng giao dịch chi thuộc từng phần. Câu hỏi số dư đọc số dư hiện tại của sổ. Hội thoại giữ Dừng và Thử lại.

## Android Home Widget

- Launcher đọc snapshot trong SharedPreferences khi Flutter chưa mở. Khi app chạy, snapshot cập nhật theo stream tài chính và Công việc, khi mở lại app và khi qua ngày. Flutter tính hai mốc nửa đêm theo ngày địa phương. API overview nhận ranh giới tháng UTC và bộ lọc chi dùng hai mốc ngày địa phương tương ứng. Công việc hiển thị là mục chưa hoàn thành đầu tiên còn hiệu lực trong khoảng truy vấn 30 ngày.
- Nhấn Chi hôm nay mở Dòng tiền của tháng hiện tại. Nhấn Việc sắp tới mở đúng ID gắn với thẻ, hoặc danh sách Công việc nếu chưa có mục. Nếu dữ liệu thay đổi khi Flutter đã tắt, widget hiển thị snapshot gần nhất. Android làm mới phần hiển thị theo lịch launcher. Ngày chi đã hết hạn hiển thị lời nhắc mở app để tải dữ liệu ngày mới. Màn chi tiết có trạng thái công việc đã bị xóa nếu người dùng nhấn một snapshot cũ.
- App hiện chưa có luồng tài khoản. Khi nhóm thêm logout/đổi tài khoản, gọi `HomeWidgetSync.clear()` trước khi thay hoặc hủy repository và composition root của phiên cũ. Chỉ tạo bộ đồng bộ mới khi có repository của phiên mới. Tiêu chí sau đăng xuất chờ kiểm chứng.

## Giọng nói trong Chat

- Nút micro mở trình nhận dạng tiếng Việt của Android qua `RecognizerIntent`. Kết quả nối vào ô nhập và có thể sửa trước khi người dùng bấm Gửi. Android có thể dùng dịch vụ nhận dạng do thiết bị cấu hình. [API Android RecognizerIntent](https://developer.android.com/reference/android/speech/RecognizerIntent)
- Từ chối quyền, thiếu dịch vụ hoặc lỗi nhận dạng giữ nội dung đã nhập và hiển thị thông báo tương ứng. Hủy trình nhận dạng giữ nội dung và quay lại Chat.

## Tệp thay đổi

- Điểm chạy và điều hướng gồm `lib/main.dart`, `lib/app/integration/finance_bindings.dart`, `lib/app/router/app_shell.dart` và `lib/dev/main_tasks_day_demo.dart`.
- Native Inbox gồm `bank_drafts.dart`, `android_bank_draft_store.dart`, `bank_draft_editor.dart`, `native_inbox_page.dart`, `bank_notice_card.dart` và Android `TV3Store.kt`, `MainActivity.kt`.
- Trợ lý gồm `fake_assistant_service.dart`, `assistant_page.dart` và `expense_totals.dart`. `remote_finance_repository.dart` và `jar_repository.dart` chuyển mã HTTP để phân biệt từ chối khoản chi và kết quả chưa rõ.
- Widget gồm `home_widget_sync.dart`, `FinAiHomeWidget.kt`, `AndroidManifest.xml`, `res/layout/finai_home_widget.xml` và `res/xml/finai_home_widget.xml`.
- Giọng nói gồm `TV3SpeechInput.kt`, `MainActivity.kt`, `AndroidManifest.xml`, `android_tv3_bridge.dart`, `assistant_page.dart` và `assistant_page_test.dart`.
- Test bổ sung hoặc cập nhật gồm `bank_drafts_test.dart`, `home_widget_sync_test.dart`, `native_inbox_page_test.dart`, `bank_notice_card_test.dart` và `fake_assistant_service_test.dart`.

## Kết quả kiểm thử

| Phạm vi | Lệnh hoặc phép kiểm tra | Kết quả |
| --- | --- | --- |
| Phân tích tĩnh bản cuối | `flutter analyze --no-pub` | Không có vấn đề. |
| Bộ test đầy đủ trước khi bổ sung giọng nói | `flutter test --no-pub --concurrency=2 --reporter expanded` | 297 đạt, 25 bỏ qua vì chưa cấu hình API thử nghiệm hoặc `CACHE_SQLITE_NODE`. |
| Test TV3 trên bản cuối | `flutter test --no-pub --concurrency=2 test/unit/features/assistant test/unit/features/native_inbox test/widget/features/assistant test/widget/features/native_inbox test/widget/app/integrated_shell_test.dart` | 64 đạt. Bao gồm sự kiện vào hàng chờ trước khi Flutter sẵn sàng, trùng live/pending, thiếu quyền, lỗi SQLite giả lập, retry sau mất phản hồi, tính ngày địa phương và nhập giọng nói. |
| SQL Native và tài nguyên | DDL SQLite trích từ `TV3Store.kt` chạy với `node:sqlite` trong bộ nhớ, parse XML và `git diff --check` | Đạt. Bảng Inbox và lịch nhắc cũ giữ được dữ liệu, khóa nguồn duy nhất và chuyển trạng thái có điều kiện hoạt động. |
| Android debug bản cuối | `flutter build apk --debug --no-pub -t lib/main.dart` | Build thành công. APK ở `build/app/outputs/flutter-apk/app-debug.apk`. |
| Thiết bị Android | `adb devices -l` | Danh sách trống. Các ca launcher, nhận sự kiện Native khi Flutter chưa sẵn sàng, UI TPBank và nhận dạng giọng nói chờ TV4. |

Backend và schema tài chính giữ nguyên. Các kiểm thử chạy với fake, dữ liệu test hoặc SQLite trong bộ nhớ. Nhánh chưa commit hoặc push.

## TV4 kiểm tra điện thoại

1. Chạy `adb devices -l`, xác nhận trạng thái `device`, cài APK debug bằng `adb install -r build/app/outputs/flutter-apk/app-debug.apk`. APK bàn giao dùng URL mặc định `http://127.0.0.1:3000`. Nếu backend lab nối USB, chạy `adb reverse tcp:3111 tcp:3111` và dùng `TASKS_API_BASE_URL=http://127.0.0.1:3111/api` khi build.
2. Vào Công việc → Native Inbox. Với quyền đọc thông báo tắt, kiểm tra thông báo thiếu quyền và nút mở Cài đặt. Bật quyền, đưa FinAI ra khỏi danh sách gần đây và dùng thông báo ngân hàng đã được phép nhận hoặc fixture trong môi trường lab. Xác minh sự kiện có thể đến khi Flutter chưa sẵn sàng, rồi mở lại FinAI và kiểm tra chỉ có một bản nháp. Ghi riêng tình huống Android Force stop nếu thực hiện vì đây là trạng thái khác.
3. Bật Hiện nội dung và đối chiếu số tiền, chiều thu/chi, ghi chú đã che và thời điểm của thông báo TPBank. Kiểm tra xem/sửa/bỏ qua, xác nhận khoản chi trong backend lab, bấm liên tiếp, thử lỗi lưu và phục hồi. Mô phỏng mất phản hồi sau commit ở lab rồi chọn Thử lưu lại. Đối chiếu chỉ có một khoản chi trong sổ và khoản thu vẫn ở hàng chờ. Che thông tin cá nhân nếu lưu ảnh.
4. Thêm widget FinAI từ launcher. So số chi và mục việc với app. Sửa dữ liệu bằng luồng được phép trên backend lab, kiểm tra widget cập nhật. Đóng app và kiểm tra snapshot. Nhấn từng phần khi app đang mở và khi app đã đóng. Kiểm tra dữ liệu rỗng, ngày mới và mục đã bị xóa sau khi snapshot được tạo.
5. Mở chat từ shell chính, hỏi tổng chi của khoảng đang chọn, tổng chi hôm nay và số dư. Kiểm tra rỗng, backend mất kết nối, Thử lại và Dừng trong kịch bản chậm.
6. Trên Android, nhấn micro ở Chat và thử từ chối quyền, cấp quyền, nói tiếng Việt, hủy bằng nút quay lại và thử khi dịch vụ nhận dạng không khả dụng. Sau khi có chữ, sửa trong ô nhập rồi bấm Gửi. Xác minh câu hỏi chỉ xuất hiện sau lần bấm Gửi.

## Chạy thử Android Studio · 02/12/2026

- Mở module Android của FinAI trong Android Studio và cài APK lên máy ảo Android 7.0 (API 24) bằng `adb install -r`.
- Lần đầu vào MainActivity bị lỗi `ClassCastException` ở lúc khôi phục lịch nhắc. Android API 24 thiếu giao diện `AutoCloseable` trên `SQLiteOpenHelper`. `TV3Store` nay khai báo `java.io.Closeable` để dùng phương thức đóng đã có. Schema và dữ liệu SQLite không cần chuyển đổi.
- Build lại bằng `flutter build apk --debug --no-pub -t lib/main.dart` thành công. Sau khi cập nhật APK, ADB báo `Status: ok` và FinAI là activity ở tiền cảnh. Đây là ca khởi chạy trên máy ảo. Các ca thiết bị thật trong danh sách TV4 vẫn chờ thực hiện.

## Kiểm thử bản tích hợp TV2–TV3 · 03/12/2026

Chạy `lib/main.dart` trên máy ảo `emulator-5554`, Android 7.0 (API 24). ADB chỉ liệt kê máy ảo trong đợt chạy này. NestJS dùng prefix `/api` tại `http://127.0.0.1:3313/api`, nối qua `adb reverse tcp:3313 tcp:3313`. Backend áp dụng toàn bộ migration, gồm migration TV2, trên PostgreSQL QA tạo riêng. Các ca ghi dùng fixture đã che thông tin và dữ liệu QA. Hai thông báo TPBank thật đã ghi trong phần bằng chứng trước đây không được tính lại cho đợt này.

| Ca | Kết quả và môi trường |
| --- | --- |
| Native Inbox thiếu quyền | **Đạt trên máy ảo.** Hiện cảnh báo thiếu quyền. Quyền listener của gói QA được cấp tạm qua ADB và khôi phục sau thử nghiệm. Việc Android giao thông báo thực đến listener khi tiến trình Flutter chưa khởi động còn chờ thiết bị. |
| Pending trước Flutter và chống trùng | **Đạt trên máy ảo với SQLite fixture.** Bốn dòng pending với ba sourceKey được nạp trước khi mở app, tạo đúng ba bản nháp và hàng pending được dọn. Trùng giữa live và pending, giữ pending khi lỗi lưu được xác minh bằng test tự động. |
| Nội dung TPBank, sửa và bỏ qua | **Đạt trên máy ảo với fixture.** Hiển thị chi 75.000 đ, thu 35.000 đ và thời điểm địa phương của thông báo. Đã sửa tên bản nháp chi rồi bỏ qua mẫu chi 10.000 đ. Sửa parser thời điểm TPBank dạng `dd/MM/yy;HH:mm`; test fixture tái hiện lỗi và đã chạy lại. |
| Chi, mất phản hồi và thử lại | **Đạt trên máy ảo và test tích hợp thật.** Server đã trả 201 nội bộ trước khi ngắt phản hồi lần đầu. App hiện Thử lưu lại. Audit ghi hai lần với cùng `bank:qa-expense` và cùng body, sổ chỉ có một giao dịch cho khóa này. Xác nhận đồng thời được bao phủ bằng test tự động. |
| Đối chiếu sổ | **Đạt trên máy ảo và qua API.** Sau lần thử trong UI, Trang chủ hiện số dư 912.500 đ và chi 87.500 đ, Dòng tiền hiện hai giao dịch. Chi 75.000 đ đi từ tiền chưa phân bổ, hũ thử nghiệm vẫn ghi 12.500 đ đã chi. Test tích hợp đối chiếu số dư, chi và báo cáo. |
| Xác nhận khoản thu Native Inbox | **Phụ thuộc TV1.** Repo hiện chưa có API ghi thu trực tiếp hỗ trợ idempotency. Bản nháp thu vẫn xem, sửa và bỏ qua được. API xác nhận của TV2 dùng cho khoản dự kiến. |
| Launcher và snapshot | **Đạt trên máy ảo một phần.** Đã thêm widget QA, thấy 87.500 đ và tên việc từ fixture trên launcher. Sau một khoản chi QA riêng và mở app từ widget, chi cập nhật lên 162.500 đ. Cả phần Chi hôm nay và Việc sắp tới đã điều hướng đến Dòng tiền và chi tiết đúng công việc khi app còn tiến trình. Ca mở lạnh từng vùng và công việc bị xóa giữa lúc chụp snapshot và nhấn chưa có kết quả xác nhận. |
| Ngày mới, dữ liệu rỗng và phiên tài khoản | **Đạt kiểm tra tự động** cho chuyển ngày, dữ liệu rỗng và lệnh `HomeWidgetSync.clear()` qua platform channel giả lập. Chờ xác minh trên launcher tại thời điểm đổi ngày. Chưa có luồng đăng xuất/đổi tài khoản để gọi clear khi kết thúc phiên. |
| Trợ lý và dữ liệu thật | **Đạt trên máy ảo và test tích hợp.** Chat hiện nhãn mô phỏng và trả công việc QA. Test tích hợp đối chiếu số dư, chi hôm nay, chi khoảng chọn và công việc qua repository/API thật. Mất kết nối, Thử lại và Dừng đạt qua test tự động. |
| Giọng nói | **Đạt một phần trên máy ảo.** Từ chối mic và thiếu dịch vụ nhận dạng đều giữ nội dung đang nhập. Test tự động bao phủ nhận chữ, sửa trước gửi, hủy và không tự gửi. Máy ảo AOSP thiếu dịch vụ nhận dạng để nói tiếng Việt trực tiếp. |

### Lệnh đã chạy

| Lệnh | Kết quả |
| --- | --- |
| `git status --short` trước khi sửa | Ghi nhận thay đổi TV2 và TV3 trong working tree. |
| `node backend/scripts/serve-tv3-qa.mjs` | Khởi động backend thử nghiệm, xác minh prefix và áp migration TV2 trên DB QA riêng. |
| `node scripts/check-tv2-planning.mjs` trong `backend` | 66 kiểm tra HTTP đạt. |
| `flutter analyze --no-pub` | Không có vấn đề. |
| `flutter test --no-pub --reporter expanded --dart-define=TV3_FINANCE_API_BASE_URL=http://127.0.0.1:3313/api test/unit/features/native_inbox test/unit/features/assistant test/unit/features/finance test/widget/features/native_inbox test/widget/features/assistant test/widget/features/finance test/widget/app test/integration/finance_reader_real_test.dart` | 72 test đạt. |
| `flutter test --no-pub test/unit/features/native_inbox/home_widget_sync_test.dart` | 2 test đạt, gồm ca đổi ngày mới. |
| `flutter test --no-pub --dart-define=TV3_QA_API_BASE_URL=http://127.0.0.1:3313/api test/integration/tv3_bank_retry_real_test.dart` | 1 test đạt với NestJS và PostgreSQL thật. |
| `flutter build apk --debug --no-pub -t lib/main.dart --dart-define=TASKS_API_BASE_URL=http://127.0.0.1:3313/api` với `FINAI_TV3_QA_APK=1` | Build thành công, lưu bản QA tại `build/app/outputs/flutter-apk/app-tv3-qa.apk`. `adb install -r` và khởi chạy gói `vn.edu.finai.finai.tv3qa` thành công. |
| `flutter build apk --debug --no-pub -t lib/main.dart` | Build debug thường thành công tại `build/app/outputs/flutter-apk/app-debug.apk`. |

### File thay đổi trong đợt kiểm thử

- `lib/features/native_inbox/domain/bank_notification_parser.dart` và `test/unit/features/native_inbox/tpbank_notification_test.dart` sửa và khóa hồi quy thời điểm TPBank.
- `android/app/build.gradle.kts` thêm hậu tố gói riêng khi bật build QA, để cài song song.
- `backend/scripts/serve-tv3-qa.mjs` chuẩn bị DB QA, áp migration và mô phỏng mất phản hồi sau commit. `tool/tv3_qa_seed_inbox.mjs` tạo bản SQLite từ fixture đã che dữ liệu.
- `test/integration/tv3_bank_retry_real_test.dart` và `test/unit/features/native_inbox/home_widget_sync_test.dart` kiểm tra retry qua API thật và vòng đời snapshot.
- `docs/architecture/tv3_delivery.md` ghi điều kiện và kết quả nghiệm thu.

### TV4 nghiệm thu trên điện thoại

1. Khởi động backend QA, chạy `adb devices -l` và `adb reverse tcp:3313 tcp:3313`, rồi cài APK QA. Ghi model máy và API level.
2. Tắt rồi bật quyền đọc thông báo trong Cài đặt. Đưa app ra khỏi danh sách gần đây, gửi thông báo được phép nhận hoặc dùng fixture lab rồi mở app. Ghi riêng bằng chứng Android listener nhận sự kiện khi Flutter chưa chạy. Kiểm tra một bản nháp mỗi sourceKey, nội dung TPBank, sửa, bỏ qua và retry khoản chi trên DB QA. Nếu dùng thông báo thật, che dữ liệu cá nhân khi chụp màn hình và ghi rõ nguồn bằng chứng.
3. Thêm widget FinAI, đối chiếu số chi và công việc, sửa một công việc hoặc ghi chi QA và chờ widget cập nhật. Mở từng vùng từ launcher khi app đang mở và khi tiến trình đã dừng. Tạo snapshot có công việc, xóa việc trên backend QA rồi mở từ snapshot để kiểm tra màn xử lý ID đã mất. Kiểm tra ngày mới và khi không có công việc. Khi có luồng tài khoản, gọi `HomeWidgetSync.clear()` lúc kết thúc phiên và kiểm tra snapshot cũ biến mất.
4. Trên máy có dịch vụ nhận dạng, nói tiếng Việt, sửa bản chép và kiểm tra chat chỉ gửi sau khi bấm Gửi. Thử hủy, từ chối quyền và tắt dịch vụ nhận dạng với nội dung gõ sẵn. Mở chat và đối chiếu bốn truy vấn với API; gây mất kết nối và dùng Thử lại, dùng phản hồi chậm để thử Dừng.

## Khoản ngân hàng chờ xác nhận trên Trang chủ, 23/12/2026

- Ba API của TV1: `POST /finance/incomes`, `PUT /finance/transactions/:id`, `DELETE /finance/transactions/:id`. Cả ba bắt buộc `Idempotency-Key`, không đổi schema.
- Sửa giữ nguyên chiều thu hoặc chi. Sửa hoặc xóa làm một nguồn tiền xuống dưới 0 bị từ chối với mã 400. Xóa khoản sinh từ dự kiến đưa khoản dự kiến về trạng thái chờ.
- Trang chủ hiện khoản đọc từ thông báo với nhãn "Chờ xác nhận", chưa tính vào số dư. Có Ghi, Bỏ qua, Ghi tất cả và chạm để sửa. Khoản chi trùng số tiền và ngày với sổ phải xem lại trước khi ghi.
- Lỗi 4xx đưa bản nháp về trạng thái sửa được. Mất phản hồi giữ trạng thái chờ kết quả và gửi lại cùng khóa.
- Android nhắc ngay khi có giao dịch mới trong 10 phút và nhắc gom lúc khoảng 21 giờ nếu còn khoản chờ. Hai thông báo này dùng kênh "Xác nhận khoản ngân hàng", ẩn nội dung trên màn hình khóa.
- App không xóa thông báo của ngân hàng và không xóa bản nháp cũ khi cập nhật.
- Màn Native Inbox đổi tên thành "Thông báo ngân hàng", mở từ Hồ sơ.

## AI riêng của nhóm trong màn chat, 24/12/2026

- Màn chat mặc định dùng AI của nhóm: TF-IDF + Logistic Regression, chạy trên máy. Toàn bộ logic ở `lib/features/assistant/finai_ai/finai_ai.dart`.
- Gemini vẫn còn trong mã. Khi máy chủ có bật, người dùng tự đổi trong menu ba chấm. Khi không đổi, câu chat không gửi ra ngoài máy.
- AI xem số dư, chi tiêu, tiền vào, hũ, công việc, tiến độ. Ghi khoản và tạo việc chỉ chạy sau khi người dùng bấm nút xác nhận.
- Cách dạy thêm câu và chấm điểm: `tool/assistant_ai/HUONG_DAN.md`.
