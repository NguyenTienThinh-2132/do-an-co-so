# AI riêng của nhóm FinAI

AI này hiểu câu hỏi tiếng Việt về tiền và công việc, chạy ngay trên điện thoại. Nó không gọi Gemini và không gửi câu chat đi đâu. Số liệu vẫn đọc từ máy chủ FinAI như các màn hình khác.

## Tệp nào làm gì

| Tệp | Việc |
| --- | --- |
| `lib/features/assistant/finai_ai/finai_ai.dart` | **Toàn bộ AI nằm ở đây**: đoán ý định, tách ngày giờ và số tiền, trả lời |
| `lib/features/assistant/finai_ai/trong_so.dart` | Trọng số đã học. Sinh tự động, không sửa tay |
| `tool/assistant_ai/du_lieu_mau.txt` | Câu để dạy |
| `tool/assistant_ai/cau_kiem_tra.tsv` | Câu để chấm điểm, không dùng để dạy |
| `tool/assistant_ai/viet_tat.json` | Từ viết tắt: `bn` là `bao nhieu` |
| `tool/assistant_ai/huan_luyen.py` | Huấn luyện, chấm điểm, xuất trọng số |
| `tool/assistant_ai/ket_qua.md` | Điểm và ma trận nhầm lẫn lần gần nhất |

## Một câu đi qua ba bước

1. **Đoán ý định** bằng TF-IDF + Logistic Regression. Có 11 ý định: `so_du`, `chi_tieu`, `thu_nhap`, `hu`, `xem_viec`, `tien_do`, `ghi_chi`, `ghi_thu`, `tao_viec`, `chao`, `ngoai_pham_vi`.
2. **Tách thông tin** bằng luật: "hôm qua", "8h tối", "2tr5". Chiều tiền trong "mẹ cho" và "cho mẹ" cũng xét bằng luật ở bước này.
3. **Trả lời** bằng số trong sổ. Ghi khoản hoặc tạo việc luôn chờ người dùng bấm nút.

Xác suất cao nhất dưới 0,3 thì AI nói chưa hiểu.

## Dạy thêm câu mới

1. Mở `du_lieu_mau.txt`, thêm dòng dạng `ý_định | câu`. Dùng `{a/b/c}` cho các cách nói thay thế:

   ```
   chi_tieu | {nay/hôm nay} {đốt/xài} {bao nhiêu/nhiêu} rồi
   ```

2. Chạy ở thư mục gốc của repo:

   ```
   pip install scikit-learn numpy
   python tool/assistant_ai/huan_luyen.py
   ```

3. Xem `ket_qua.md`, chú ý mục "Câu đoán sai".
4. Kiểm tra Dart khớp Python: `flutter test test/unit/features/assistant`
5. Build lại app.

Muốn thêm ý định mới thì thêm câu vào `du_lieu_mau.txt`, thêm nhánh `case` trong hàm `_reply` của `finai_ai.dart`, và thêm câu kiểm tra.

## Công thức

- `tfidf = số lần xuất hiện × (ln((1 + N) / (1 + df)) + 1)`, rồi chia cho độ dài vector.
- `P(ý định k) = e^(w_k·x + b_k) / tổng e^(w_j·x + b_j)`
- Đặc trưng: từ đơn, cặp từ, cụm 3 và 4 ký tự trong từng từ, sau khi bỏ dấu.
- Trọng số nén còn 1 byte mỗi số, nên xác suất trong app lệch Python tối đa khoảng 0,03.

## Cần nhớ khi viết báo cáo

- Câu dạy và câu kiểm tra hiện do trợ lý AI soạn, **chưa phải câu của người dùng thật**. Điểm bộ kiểm tra vì vậy cao hơn thực tế. Kiểm tra chéo trong `ket_qua.md` sát hơn.
- Nhóm nên tự viết ít nhất 150 câu cho `cau_kiem_tra.tsv`, không xem trước câu dạy. Viết xong thì khóa lại.
- Không đưa thông báo ngân hàng hoặc tên, số tài khoản thật vào các tệp này.

## AI chưa làm được

- Chưa nhớ câu trước. "Còn hôm qua thì sao?" phải hỏi lại đủ ý.
- Chưa sửa hoặc xóa giao dịch bằng lời. Vào Trang chủ, chạm giao dịch để sửa.
- Chưa đọc số viết bằng chữ như "năm mươi nghìn".
- Câu gộp nhiều khoản như "cơm 40k nước 10k" phải nói từng khoản.
- Ghi khoản thu cần máy chủ đã có API `POST /finance/incomes`.

Nếu máy chủ có bật Gemini, màn chat có nút ba chấm để đổi qua lại. Mặc định luôn là AI của nhóm.
