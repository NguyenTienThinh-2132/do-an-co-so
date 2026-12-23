# Kết quả bộ hiểu ý định

- Câu huấn luyện: 961, sinh từ 108 mẫu câu viết tay.
- Câu kiểm tra viết riêng: 79; trùng hoàn toàn với câu huấn luyện: 8.
- Kiểm tra chéo 5 phần, tách theo mẫu câu: Macro-F1 0.665 (từng phần: 0.70, 0.58, 0.63, 0.77, 0.65).
- Bộ kiểm tra: đúng 79/79, Macro-F1 1.000.
- Mô hình: 1939 đặc trưng, tệp Dart 57 KB.

Câu mẫu và câu kiểm tra do trợ lý AI soạn, chưa phải câu của người dùng thật, và mẫu câu đã được bổ sung sau khi xem lỗi. Vì vậy điểm bộ kiểm tra cao hơn thực tế; điểm kiểm tra chéo sát thực tế hơn. Nhóm cần thay bộ kiểm tra bằng câu tự viết trước khi đưa số vào báo cáo.

```
               precision    recall  f1-score   support

         chao       1.00      1.00      1.00         5
     chi_tieu       1.00      1.00      1.00        10
      ghi_chi       1.00      1.00      1.00        10
      ghi_thu       1.00      1.00      1.00         6
           hu       1.00      1.00      1.00         6
ngoai_pham_vi       1.00      1.00      1.00         9
        so_du       1.00      1.00      1.00         8
     tao_viec       1.00      1.00      1.00         7
     thu_nhap       1.00      1.00      1.00         6
      tien_do       1.00      1.00      1.00         5
     xem_viec       1.00      1.00      1.00         7

     accuracy                           1.00        79
    macro avg       1.00      1.00      1.00        79
 weighted avg       1.00      1.00      1.00        79

```

Ma trận nhầm lẫn (hàng: đúng, cột: đoán):

| | chao | chi_tieu | ghi_chi | ghi_thu | hu | ngoai_pham_vi | so_du | tao_viec | thu_nhap | tien_do | xem_viec |
|---|---|---|---|---|---|---|---|---|---|---|---|
| chao | 5 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| chi_tieu | 0 | 10 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| ghi_chi | 0 | 0 | 10 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| ghi_thu | 0 | 0 | 0 | 6 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| hu | 0 | 0 | 0 | 0 | 6 | 0 | 0 | 0 | 0 | 0 | 0 |
| ngoai_pham_vi | 0 | 0 | 0 | 0 | 0 | 9 | 0 | 0 | 0 | 0 | 0 |
| so_du | 0 | 0 | 0 | 0 | 0 | 0 | 8 | 0 | 0 | 0 | 0 |
| tao_viec | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 7 | 0 | 0 | 0 |
| thu_nhap | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 6 | 0 | 0 |
| tien_do | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 5 | 0 |
| xem_viec | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 7 |

Câu đoán sai:

