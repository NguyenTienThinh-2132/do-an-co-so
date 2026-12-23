import '../../dashboard/domain/dashboard_repository.dart';

const _keywords = {
  FinanceCategory.food:
      'an sang|an trua|an toi|an uong|an vat|do an|quan an|com|com tam|bun|pho bo|an pho|banh mi|tra sua|'
      'nuoc uong|ca phe|cafe|coffee|highlands|phuc long|starbucks|katinat|kfc|lotteria|jollibee|pizza|'
      'nha hang|grabfood|grab food|shopeefood|shopee food|befood|bach hoa xanh|bhx|winmart|coopmart|'
      'co opmart|sieu thi',
  FinanceCategory.transport:
      'grab|grabbike|grabcar|xanh sm|gojek|taxi|xang|xang xe|do xang|petrolimex|pvoil|gui xe|ve xe|'
      'xe buyt|xe khach|tau hoa|ve tau|may bay|ve may bay|vexere|vetc|epass|vietjet|vietnam airlines',
  FinanceCategory.shopping:
      'shopee|lazada|tiki|tiktok shop|sendo|quan ao|giay dep|mua sam|uniqlo|the gioi di dong|'
      'dien may xanh|fpt shop|cellphones|guardian|hasaki|my pham',
  FinanceCategory.education:
      'hoc phi|tien hoc|khoa hoc|hoc them|mua sach|nha sach|tien sach|giao trinh|fahasa|photocopy|'
      'in tai lieu|ielts|toeic|le phi thi',
  FinanceCategory.housing:
      'tien nha|tien tro|tien phong|thue nha|thue phong|phong tro|tien dien|tien nuoc|dien luc|evn|'
      'cap nuoc|internet|tien mang|wifi|fpt telecom|chung cu|phi quan ly|tien gas',
};

const _accented = {
  'a': 'àáảãạăằắẳẵặâầấẩẫậ',
  'e': 'èéẻẽẹêềếểễệ',
  'i': 'ìíỉĩị',
  'o': 'òóỏõọôồốổỗộơờớởỡợ',
  'u': 'ùúủũụưừứửữự',
  'y': 'ỳýỷỹỵ',
  'd': 'đ',
};
final _plain = {
  for (final entry in _accented.entries)
    for (final letter in entry.value.split('')) letter: entry.key,
};

/// Đoán danh mục chi từ nội dung chuyển khoản. Cụm dài nhất thắng, để
/// "grabfood" là ăn uống còn "grab" là di chuyển. Không rõ thì trả Khác.
FinanceCategory classifyBankExpense(String? content) {
  final text = (content ?? '')
      .toLowerCase()
      .split('')
      .map((letter) => _plain[letter] ?? letter)
      .join()
      // Tên miền như shopee.com không được hiểu là "cơm".
      .replaceAll(RegExp(r'\.com\b'), ' ')
      .replaceAll(RegExp('[^a-z0-9]+'), ' ');
  var best = FinanceCategory.other;
  var length = 0;
  for (final entry in _keywords.entries) {
    for (final word in entry.value.split('|')) {
      if (word.length > length && ' $text '.contains(' $word ')) {
        best = entry.key;
        length = word.length;
      }
    }
  }
  return best;
}

/// Danh mục đã lưu trong bản nháp. Bản nháp cũ chưa có thì đoán lại từ ghi chú.
/// Bản đang chờ kết quả lưu phải giữ đúng nội dung đã gửi, khi đó là Khác.
FinanceCategory bankDraftCategory(Map<String, Object?> draft) =>
    FinanceCategory.values.asNameMap()[draft['category']] ??
    (draft['state'] == 'saving'
        ? FinanceCategory.other
        : classifyBankExpense(draft['note'] as String?));
