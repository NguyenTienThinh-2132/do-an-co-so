# Bàn giao TV2 FinAI · 03/12/2026

TV2 chạy qua Flutter → NestJS → Prisma → PostgreSQL. Điểm vào là Ngân sách ở Trang chủ, Hạn mức, cân bằng và mục tiêu ở Quản lý hũ, và nút Khoản dự kiến và dự báo ở Dòng tiền. Các màn dùng tháng đang chọn của shell chính.

## Quy tắc dữ liệu

- Ngân sách được lưu theo sổ và khóa tháng `YYYY-MM`. Ranh giới tháng là nửa đêm địa phương được chuyển sang UTC, gồm đầu kỳ và loại thời điểm cuối kỳ. Điều chỉnh tỷ lệ hiện tại cập nhật hạn mức hũ khi đọc. Hàm `split` chia VND nguyên theo phần dư lớn nhất và dùng ID để phá hòa. Chưa có ngân sách vẫn trả mọi hũ hoạt động, kèm số đã chi trong kỳ. Với hạn mức dương, 80% trở lên là cảnh báo, đúng 100% là chạm, lớn hơn 100% là vượt. Hạn mức 0 và chi dương được tính là vượt và tỷ lệ để trống.
- Khoản dự kiến là hàng riêng, có chiều thu/chi, ngày, danh mục và hũ tùy chọn. Sửa và hủy chỉ áp dụng khi đang chờ. Nút xác nhận trên Flutter ghi nhận thời điểm hôm nay. Giao dịch thực tế và cập nhật trạng thái nằm trong cùng transaction. `planned_id` duy nhất bảo vệ cả khi người gọi đổi mã yêu cầu. Nếu phản hồi mất, có thể thử lại trong cùng hộp thoại với đúng mã và nội dung.
- Dự báo lấy số dư đầu sổ cộng giao dịch thật trước cuối tháng, cộng các khoản dự kiến có dấu thuộc tháng đang xem. Khoản đã ghi nhận rời tập dự kiến. Lịch sử báo cáo chỉ cộng giao dịch thật. UI Trang chủ cũng hiện các khoản dự kiến trong tháng.
- Cân bằng hũ cho người dùng chọn nguồn, đích và số tiền, sau đó xem số dư trước và sau. Backend so phiên bản sổ, trạng thái khóa, hũ còn hoạt động và tiền nguồn trước khi ghi. Một bản ghi chuyển hũ là bút toán hai chiều và cũng là lịch sử. Tổng sổ và chi trong kỳ giữ nguyên khi chuyển. Tổng phân bổ vẫn lấy từ lịch sử phân bổ. Số dư hũ bằng phân bổ cộng thu và chuyển ròng, trừ chi.
- Mục tiêu dùng số dư hũ hiện tại, số còn thiếu và số tháng còn lại tính theo các kỳ 30 ngày làm tròn lên. Khoảng dương dưới một tháng dùng một kỳ để tính mức cần tích lũy. Trạng thái nguy cơ dựa trên dòng tiền ròng của hũ trong 30 ngày gần đây, chiếu theo số ngày còn lại. Cần ít nhất một dấu mốc dòng tiền từ đầu cửa sổ 30 ngày trở về trước để phân loại. Đạt và quá hạn là trạng thái ưu tiên.
- TV1 còn cần đưa vào API sửa/xóa giao dịch thực tế. Luồng Native Inbox và ghi chi thủ công tiếp tục qua `POST /finance/expenses`, cùng sổ và cơ chế receipt. Luồng lưu khoản thu từ Native Inbox vẫn theo phạm vi TV3 trước đó.

## Tệp thay đổi

- Backend gồm `backend/prisma/schema.prisma`, migration `20261203090000_tv2_finance_planning/migration.sql`, `finance.service.ts`, `finance.controller.ts` và `planning.rules.ts`.
- Flutter gồm `finance_planning.dart`, `finance_planning_screen.dart`, `remote_finance_repository.dart`, `jar_repository.dart`, `jar_view_data.dart`, `dashboard_screen.dart`, `jars_screen.dart`, `cash_flow_screen.dart`, `finance_bindings.dart`, `app_shell.dart`, `main_tasks_day_demo.dart` và `main.dart`.
- Kiểm thử mới gồm `backend/scripts/check-tv2-planning.mjs` và `test/widget/features/finance/finance_planning_screen_test.dart`.

Migration thêm bảng và cột nullable hoặc có mặc định. Cột ngân sách cũ của sổ được giữ cho API cũ. Giá trị đó không tự gán vào tháng bất kỳ vì dữ liệu trước đây không có khóa tháng. Phép kiểm tra tạo database riêng, áp dụng schema cũ, chèn dữ liệu cũ, áp dụng migration mới rồi chạy API thật. Script dọn database do nó tạo khi kết thúc. Migration chưa áp dụng lên database làm việc của người dùng.

## Nghiệm thu TV4

1. Trên backend nghiệm thu, chạy `node node_modules/prisma/build/index.js migrate deploy`, `node node_modules/prisma/build/index.js generate`, build và mở API. Cài APK debug bằng `adb install -r build/app/outputs/flutter-apk/app-debug.apk`. Với endpoint mặc định của APK, dùng `adb reverse tcp:3000 tcp:3000`.
2. Ở Trang chủ, chọn một tháng trống rồi mở Ngân sách. Đối chiếu đủ hũ và trạng thái chưa thiết lập. Thiết lập ngân sách lẻ, đối chiếu tổng hạn mức và ghi các khoản chi thử ở ngưỡng dưới 80%, đúng 80%, đúng 100% và vượt 100%.
3. Tạo một khoản thu và một khoản chi dự kiến. Sửa ngày hoặc số tiền, hủy một khoản, rồi xác nhận khoản còn lại. Kiểm tra Dòng tiền, số dư hũ và dự báo. Thử phá kết nối ngay sau xác nhận trên backend nghiệm thu rồi bấm Thử lại, kiểm tra chỉ có một giao dịch phát sinh.
4. Chọn hai hũ để chuyển tiền. Kiểm tra số dư trước và sau, lịch sử chuyển riêng, rồi khóa hũ nguồn và thử lại. So sánh tổng tài sản và chi tháng trước và sau.
5. Tạo mục tiêu đã đủ tiền, quá hạn và còn dưới một tháng. Đối chiếu số còn thiếu và trạng thái lịch sử. Sau đó kiểm tra ghi chi thủ công và Native Inbox trên thiết bị có thông báo ngân hàng được phép dùng, gồm retry khóa `bank:<sourceKey>`.

## Kết quả kiểm thử

- Backend chạy `npm run build`, `npm run lint`, `npm test` và `npm run test:e2e` với npm từ bộ công cụ cục bộ. Build và lint đạt, 94 unit và 45 HTTP test đạt. Vitest được chạy lại ngoài sandbox sau lỗi đổi tên cache tạm của môi trường.
- Kiểm tra PostgreSQL chạy `node scripts/check-tv2-planning.mjs`. Đạt 55 lượt HTTP. Bao gồm dữ liệu cũ, khóa `bank:<sourceKey>`, bấm lặp và đồng thời, rollback giả lập giữa transaction, giới hạn tháng, khóa nguồn, chuyển hũ và mục tiêu.
- Flutter chạy `flutter analyze --no-pub` sạch. `flutter test --no-pub --concurrency=2 --reporter expanded` có 300 ca đạt và 25 ca bỏ qua do thiếu tham số backend hoặc SQLite host. `flutter build apk --debug --no-pub -t lib/main.dart` thành công.
- `adb devices -l` trả danh sách trống. TV4 còn cần nghiệm thu trực quan trên Android, bao gồm thông báo Native Inbox thật. `git diff --check` đạt.
