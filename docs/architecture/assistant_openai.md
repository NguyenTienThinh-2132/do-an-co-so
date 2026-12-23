# Trợ lý FinAI qua Gemini hoặc OpenAI

Flutter dùng cùng URL backend hiện tại và gọi `GET /assistant/status` khi mở Trợ lý. Backend ưu tiên Gemini khi có `GEMINI_API_KEY`, tiếp theo là OpenAI khi có `OPENAI_API_KEY`. Backend báo chưa có khóa thì chat hiển thị chế độ mô phỏng. **Thử lại** gửi lại lượt lỗi qua cùng nhà cung cấp. **Dừng** hủy yêu cầu đang chờ.

## Chạy cục bộ

1. Thêm `GEMINI_API_KEY` hoặc `OPENAI_API_KEY` vào `backend/.env` hoặc biến môi trường của tiến trình NestJS. Giữ file và giá trị khóa ngoài Git và APK. Model mặc định là `gemini-3.5-flash-lite` hoặc `gpt-4.1-mini`, có thể đổi qua `GEMINI_MODEL` hoặc `OPENAI_MODEL`.
2. Build và khởi động lại backend rồi mở lại ứng dụng. Kiểm tra nhãn **Gemini qua FinAI** hoặc **OpenAI qua FinAI**. Với máy ảo, dùng cấu hình URL và ADB reverse như bản tích hợp hiện tại.
3. Thử hỏi số dư hiện tại, tổng chi hôm nay, tổng chi khoảng đang chọn và việc sắp tới. Đối chiếu với app. Thử mất mạng, **Thử lại** và **Dừng** trong lúc chờ trả lời.

NestJS dùng [Responses API](https://developers.openai.com/api/reference/resources/responses/methods/create) với `store: false`. Tin nhắn đã gửi và tối đa sáu tin trước đó làm ngữ cảnh. Công cụ đọc tài chính chỉ trả tổng hợp VND. Công cụ Công việc chỉ trả các trường tên, thời gian, trạng thái và ưu tiên của tối đa 12 công việc mỗi lần. Tên công việc có thể được gửi sang OpenAI khi người dùng hỏi về công việc. Ảnh được OCR trên thiết bị. Chữ OCR đi vào yêu cầu OpenAI khi người dùng chèn vào chat và bấm **Gửi**.

Gemini dùng endpoint Chat Completions tương thích OpenAI và cùng hai công cụ chỉ đọc. Dùng dữ liệu mẫu với Gemini Free Tier vì Google có thể dùng nội dung để cải thiện sản phẩm. [Gemini OpenAI compatibility](https://aistudio.google.com/docs/openai) · [Gemini API pricing](https://aistudio.google.com/docs/pricing#gemini-3.5-flash-lite)

Để dùng Gemini với database mẫu đã lưu, chạy `node scripts/serve-finai-sample.mjs --gemini` từ thư mục `backend`. API nghe tại `http://127.0.0.1:3111/api` và lấy khóa Gemini từ `backend/.env`. Khi bỏ `--gemini`, phiên mẫu dùng chế độ mô phỏng nếu tiến trình chưa có khóa.

Hai công cụ chỉ đọc dữ liệu. Tạo bản nháp, đối soát và ghi chi tiếp tục dùng biểu mẫu FinAI. Backend demo đang lắng nghe trên loopback và dùng sổ local. Khi đưa ra mạng, điểm tích hợp này cần nằm sau cơ chế xác thực và phân quyền của ứng dụng.
