import 'package:finai/features/dashboard/domain/dashboard_repository.dart';
import 'package:finai/features/native_inbox/domain/bank_category.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('phân loại theo nội dung, có dấu hoặc không dấu', () {
    const cases = {
      'Ăn trưa với nhóm': FinanceCategory.food,
      'CA PHE HIGHLANDS Q1': FinanceCategory.food,
      'GrabFood don 12': FinanceCategory.food,
      'thanh toan shopeefood': FinanceCategory.food,
      'GRAB*chuyen di': FinanceCategory.transport,
      'đổ xăng xe': FinanceCategory.transport,
      'SHOPEE.COM don hang': FinanceCategory.shopping,
      'Dong hoc phi HK2': FinanceCategory.education,
      'mua sách giáo trình': FinanceCategory.education,
      'tiền trọ tháng 12': FinanceCategory.housing,
      'TIEN DIEN T12': FinanceCategory.housing,
    };
    cases.forEach(
      (text, category) =>
          expect(classifyBankExpense(text), category, reason: text),
    );
  });

  test('không rõ thì để Khác, không đoán bừa', () {
    for (final text in [
      null,
      '',
      'NGUYEN VAN A chuyen tien',
      'complete order',
      'gui me',
      'thanh toan abc.com',
    ]) {
      expect(classifyBankExpense(text), FinanceCategory.other, reason: '$text');
    }
  });
}
