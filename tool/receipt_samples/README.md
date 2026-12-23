# Ảnh hóa đơn để thử chức năng quét (OCR)

126 ảnh, chia thư mục theo loại. Ảnh chỉ dùng để thử, không được đóng gói vào app.

| Thư mục | Số ảnh | Kết quả thường gặp |
| --- | --- | --- |
| `OCR_1_Bill_in_may` | 75 | Phần lớn tự điền đúng tổng tiền |
| `OCR_2_Hoa_don_GTGT` | 22 | Phần lớn tự điền đúng tổng tiền |
| `OCR_3_Dien_nuoc` | 8 | Nhiều ảnh phải tự chọn hoặc nhập |
| `OCR_4_Viet_tay` | 2 | Chưa tự điền được |
| `OCR_5_Khong_co_tong` | 17 | Để trống là đúng, ảnh không có tổng tiền đọc được |
| `OCR_6_Khac` | 2 | Bảng giá, ảnh chụp web, chưa có đáp án |

Đáp án của từng ảnh nằm trong `dap_an.csv` (mở bằng Excel).

## Cách thử

1. Giải nén dự án vào đường dẫn **không dấu, không khoảng trắng**, ví dụ `C:\dev\finai-app`. Đường dẫn có dấu như `Máy tính` làm bản Android build lỗi.
2. Mở **một** máy ảo Android trong Android Studio.
3. Mở terminal ở thư mục dự án và chạy:

   ```powershell
   flutter pub get
   flutter run -t lib/main.dart
   ```

4. Bấm đúp `tool\receipt_samples\dua_anh_vao_may_ao.cmd` để chép ảnh vào máy ảo. Nếu không dùng được file này, kéo thả ảnh từ máy tính vào cửa sổ máy ảo.
5. Trong app: **Thêm khoản chi → Quét hóa đơn → Chọn ảnh từ thư viện → Collections → From this device**, kéo xuống chọn album `OCR_...`.
6. So số tiền và ngày với ảnh hoặc `dap_an.csv`.

## Có cần backend không?

- **Chỉ xem OCR đọc đúng hay sai:** không cần. App hiện dữ liệu mẫu và vẫn điền kết quả quét vào form.
- **Đối soát và lưu khoản chi:** cần NestJS và PostgreSQL. Xem [postgresql_local.md](../../docs/integration/postgresql_local.md) và [finai_progress_demo.md](../../docs/integration/finai_progress_demo.md). Database phải áp đủ migration trong `backend/prisma/migrations`.

## Nguồn ảnh và lưu ý

Ảnh lấy từ các bộ dữ liệu nghiên cứu công khai (MC-OCR 2021 và các bản chia sẻ lại trên GitHub, Hugging Face) và từ trang web công khai. Nhóm không sở hữu các ảnh này. Một số ảnh có tên người, chữ ký hoặc thông tin khách hàng, nên chỉ chia sẻ trong nhóm để thử, không đăng công khai. Vì vậy `.gitignore` ở đây chặn các thư mục ảnh khỏi Git.
