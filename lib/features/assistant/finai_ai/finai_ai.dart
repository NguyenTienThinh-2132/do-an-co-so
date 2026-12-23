/// AI riêng của nhóm FinAI, chạy trên máy, không gọi Gemini hay dịch vụ ngoài.
///
/// Một câu đi qua ba bước, đều nằm trong tệp này:
/// 1. [BoHieuYDinh]: TF-IDF + Logistic Regression đoán ý định.
/// 2. [TachThongTin]: luật tách ngày, giờ, số tiền, tên khoản.
/// 3. [FinAiAssistant]: đọc sổ thật, trả lời, hoặc đề nghị ghi và chờ xác nhận.
///
/// Trọng số nằm ở trong_so.dart, sinh bởi tool/assistant_ai/huan_luyen.py.
/// Hướng dẫn thêm câu và huấn luyện lại: tool/assistant_ai/HUONG_DAN.md.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../../../core/types/app_failure.dart';
import '../../../core/types/result.dart';
import '../../../core/utils/money_format.dart';
import '../../../core/utils/request_id.dart';
import '../../dashboard/domain/dashboard_repository.dart';
import '../../finance/domain/expense_totals.dart';
import '../../jars/domain/jar_repository.dart';
import '../../native_inbox/domain/bank_category.dart';
import '../../tasks/domain/entities/task.dart';
import '../../tasks/domain/entities/task_draft.dart';
import '../../tasks/domain/entities/task_priority.dart';
import '../../tasks/domain/entities/task_query.dart';
import '../../tasks/domain/entities/task_status.dart';
import '../../tasks/domain/ports/task_dto.dart';
import '../../tasks/domain/ports/task_reader.dart';
import '../domain/assistant_models.dart';
import 'trong_so.dart';

// ---------------------------------------------------------------------------
// 1. Hiểu ý định
// ---------------------------------------------------------------------------

const _marks = {
  'a': 'àáảãạăằắẳẵặâầấẩẫậ',
  'e': 'èéẻẽẹêềếểễệ',
  'i': 'ìíỉĩị',
  'o': 'òóỏõọôồốổỗộơờớởỡợ',
  'u': 'ùúủũụưừứửữự',
  'y': 'ỳýỷỹỵ',
  'd': 'đ',
};
final _plain = {
  for (final entry in _marks.entries)
    for (final letter in entry.value.split('')) letter: entry.key,
};

/// Chữ thường không dấu, giữ nguyên độ dài để đối chiếu vị trí với câu gốc.
String boDau(String text) => text
    .toLowerCase()
    .split('')
    .map((letter) => _plain[letter] ?? letter)
    .join();

class YDinh {
  const YDinh(this.ten, this.xacSuat);
  final String ten;
  final double xacSuat;
}

class BoHieuYDinh {
  BoHieuYDinh._(
    this._classes,
    this._bias,
    this._scale,
    this._index,
    this._idf,
    this._weights,
  );

  factory BoHieuYDinh() => _shared ??= _load();
  static BoHieuYDinh? _shared;

  final List<String> _classes;
  final List<double> _bias, _idf;
  final double _scale;
  final Map<String, int> _index;
  final Int8List _weights;

  static BoHieuYDinh _load() {
    final json = jsonDecode(intentModelJson) as Map<String, dynamic>;
    final vocab = (json['vocab'] as String).split('\n');
    final bytes = base64Decode(intentWeightsBase64);
    return BoHieuYDinh._(
      (json['classes'] as List).cast<String>(),
      [for (final v in json['bias'] as List) (v as num).toDouble()],
      (json['scale'] as num).toDouble(),
      {for (var i = 0; i < vocab.length; i++) vocab[i]: i},
      [for (final v in json['idf'] as List) (v as num).toDouble()],
      Int8List.view(bytes.buffer, bytes.offsetInBytes, bytes.length),
    );
  }

  static final _slang = (jsonDecode(slangJson) as Map).cast<String, String>();

  /// Phải giống hệt normalize() trong huan_luyen.py.
  static String normalize(String text) {
    final s = boDau(text)
        .replaceAll(RegExp('[\u0300-\u036f]'), '')
        .replaceAll(
          RegExp(r'\d[\d.,]*\s*(?:trieu|tr|cu)\s*\d*(?![a-z])'),
          ' sotien ',
        )
        .replaceAll(
          RegExp(r'\d[\d.,]*\s*(?:k|nghin|ngan|canh|dong|vnd|d)(?![a-z])'),
          ' sotien ',
        )
        .replaceAll(RegExp(r'\d{1,3}(?:[.,]\d{3})+'), ' sotien ')
        .replaceAll(
          RegExp(r'\d{1,2}\s*(?:h|gio|:)\s*\d{0,2}(?![a-z0-9])'),
          ' giogiac ',
        )
        .replaceAll(RegExp(r'\d+'), ' so ');
    return s
        .replaceAll(RegExp('[^a-z]+'), ' ')
        .split(' ')
        .where((word) => word.isNotEmpty)
        .map((word) => _slang[word] ?? word)
        .join(' ');
  }

  static Map<String, int> _features(String text) {
    final words = normalize(text).split(' ')..removeWhere((w) => w.isEmpty);
    final out = <String, int>{};
    void add(String f) => out[f] = (out[f] ?? 0) + 1;
    for (var i = 0; i < words.length; i++) {
      add('w:${words[i]}');
      if (i + 1 < words.length) add('w:${words[i]} ${words[i + 1]}');
      final padded = ' ${words[i]} ';
      for (final n in const [3, 4]) {
        for (var j = 0; j + n <= padded.length; j++) {
          add('c:${padded.substring(j, j + n)}');
        }
      }
    }
    return out;
  }

  /// tfidf = tần suất × idf, chia độ dài vector, rồi softmax(w·x + b).
  YDinh doan(String text) {
    final x = <int, double>{};
    var norm = 0.0;
    _features(text).forEach((feature, count) {
      final i = _index[feature];
      if (i == null) return;
      final value = count * _idf[i];
      x[i] = value;
      norm += value * value;
    });
    if (x.isEmpty) return const YDinh('ngoai_pham_vi', 0);
    norm = sqrt(norm);
    final scores = [
      for (var c = 0; c < _classes.length; c++)
        x.entries.fold(
          _bias[c],
          (sum, e) =>
              sum +
              _weights[c * _index.length + e.key] * _scale * e.value / norm,
        ),
    ];
    final top = scores.reduce(max);
    final exps = [for (final s in scores) exp(s - top)];
    final total = exps.reduce((a, b) => a + b);
    return YDinh(_classes[scores.indexOf(top)], 1 / total);
  }
}

// ---------------------------------------------------------------------------
// 2. Tách ngày, giờ, số tiền
// ---------------------------------------------------------------------------

class KhoangNgay {
  const KhoangNgay(this.start, this.end, this.ten);
  final DateTime start, end;
  final String ten;
}

class TachThongTin {
  TachThongTin(this.goc, this.now) : _s = boDau(goc);
  final String goc;
  final DateTime now;
  final String _s;

  /// Vị trí đã nhận ra là ngày, giờ, tiền, để phần còn lại làm tên khoản.
  final _used = <(int, int)>[];

  DateTime _day(int offset) => DateTime(now.year, now.month, now.day + offset);

  RegExpMatch? _find(String pattern) {
    final match = RegExp('(?<![a-z0-9])(?:$pattern)(?![a-z0-9])')
        .firstMatch(_s);
    if (match != null) _used.add((match.start, match.end));
    return match;
  }

  KhoangNgay _one(int offset, String name) =>
      KhoangNgay(_day(offset), _day(offset + 1), name);

  /// null khi câu không nói rõ ngày.
  KhoangNgay? ngay() {
    final n = now;
    final days = _find(r'(\d{1,3}) ngay (?:qua|gan day|vua roi)');
    if (days != null) {
      final count = int.parse(days.group(1)!).clamp(1, 366);
      return KhoangNgay(_day(1 - count), _day(1), '$count ngày qua');
    }
    if (_find('tuan truoc|tuan roi|tuan qua') != null) {
      final monday = _day(1 - n.weekday - 7);
      return KhoangNgay(
        monday,
        DateTime(monday.year, monday.month, monday.day + 7),
        'tuần trước',
      );
    }
    if (_find('tuan nay|tuan') != null) {
      return KhoangNgay(_day(1 - n.weekday), _day(8 - n.weekday), 'tuần này');
    }
    if (_find('thang truoc|thang roi|thang qua') != null) {
      return KhoangNgay(
        DateTime(n.year, n.month - 1),
        DateTime(n.year, n.month),
        'tháng trước',
      );
    }
    final month = _find(r'thang (\d{1,2})');
    if (month != null) {
      final m = int.parse(month.group(1)!);
      if (m >= 1 && m <= 12) {
        final year = m > n.month ? n.year - 1 : n.year;
        return KhoangNgay(
          DateTime(year, m),
          DateTime(year, m + 1),
          'tháng $m/$year',
        );
      }
    }
    if (_find('thang nay|thang') != null) {
      return KhoangNgay(
        DateTime(n.year, n.month),
        DateTime(n.year, n.month + 1),
        'tháng này',
      );
    }
    if (_find('hom kia') != null) return _one(-2, 'hôm kia');
    if (_find('(?:hom|toi|sang|bua|chieu) qua') != null) {
      return _one(-1, 'hôm qua');
    }
    if (_find('ngay mot|ngay kia') != null || _word('mốt')) {
      return _one(2, 'ngày mốt');
    }
    if (_find('ngay mai|sang mai|toi mai|chieu mai|trua mai|mai') != null) {
      return _one(1, 'ngày mai');
    }
    final weekday = _find('thu (hai|ba|tu|nam|sau|bay|[2-7])|(chu nhat|cn)');
    if (weekday != null) {
      const names = ['hai', 'ba', 'tu', 'nam', 'sau', 'bay'];
      final word = weekday.group(1);
      final target = word == null
          ? 7
          : (int.tryParse(word) ?? names.indexOf(word) + 2) - 1;
      final offset = (target - n.weekday + 7) % 7;
      final date = _day(offset);
      return _one(
        offset,
        '${target == 7 ? 'chủ nhật' : 'thứ ${target + 1}'} (${date.day}/${date.month})',
      );
    }
    final date = _find(r'(?:ngay )?(\d{1,2})/(\d{1,2})(?:/(\d{4}))?');
    if (date != null) {
      final d = int.parse(date.group(1)!), m = int.parse(date.group(2)!);
      final year = int.tryParse(date.group(3) ?? '') ?? n.year;
      final start = DateTime(year, m, d);
      if (start.month == m && start.day == d) {
        return KhoangNgay(start, DateTime(year, m, d + 1), 'ngày $d/$m');
      }
    }
    if (_find('(?:hom|sang|trua|chieu|toi|bua) nay|hoi nay') != null ||
        _word('nay')) {
      return _one(0, 'hôm nay');
    }
    return null;
  }

  /// So đúng dấu, tránh nhầm "này" với "nay" hay "một" với "mốt".
  bool _word(String word) {
    final match = RegExp(
      '(?<![\\p{L}])$word(?![\\p{L}])',
      unicode: true,
    ).firstMatch(goc.toLowerCase());
    if (match == null) return false;
    _used.add((match.start, match.end));
    return true;
  }

  /// Giờ và phút, null khi câu không có giờ.
  (int, int)? gio() {
    final m = _find(
      r'(?:luc )?(\d{1,2}) ?(?:h|gio|:) ?(\d{1,2}|ruoi)?(?: ?phut)?(?: (sang|trua|chieu|toi|dem))?',
    );
    if (m == null) return null;
    var hour = int.parse(m.group(1)!);
    final minute = m.group(2) == 'ruoi'
        ? 30
        : int.tryParse(m.group(2) ?? '') ?? 0;
    final late =
        const ['chieu', 'toi', 'dem'].contains(m.group(3)) ||
        RegExp('(?:chieu|toi) (?:nay|mai|qua)').hasMatch(_s);
    if (late && hour < 12) hour += 12;
    return hour > 23 || minute > 59 ? null : (hour, minute);
  }

  /// Các số tiền khác nhau trong câu, đơn vị đồng.
  List<int> soTien() {
    final found = <int>{};
    final taken = <(int, int)>[];
    void scan(String pattern, int Function(RegExpMatch) value) {
      for (final m in RegExp(
        '(?<![a-z0-9.,/])(?:$pattern)(?![a-z0-9])',
      ).allMatches(_s)) {
        if (taken.any((t) => m.start < t.$2 && t.$1 < m.end)) continue;
        taken.add((m.start, m.end));
        _used.add((m.start, m.end));
        found.add(value(m));
      }
    }

    double number(String text) =>
        RegExp(r'^\d{1,3}(?:[.,]\d{3})+$').hasMatch(text)
        ? double.parse(text.replaceAll(RegExp('[.,]'), ''))
        : double.parse(text.replaceAll(',', '.'));
    scan(r'(\d+(?:[.,]\d{1,2})?) ?(?:trieu|tr|cu)(?: ?(ruoi|\d{1,3}))?', (m) {
      final tail = m.group(2);
      final extra = tail == null
          ? 0
          : tail == 'ruoi'
          ? 500000
          : int.parse(tail) * pow(10, 6 - tail.length).toInt();
      return (number(m.group(1)!) * 1000000).round() + extra;
    });
    scan(
      r'(\d+) ?(tram|chuc)(?: (?:k|nghin|ngan))?',
      (m) => int.parse(m.group(1)!) * (m.group(2) == 'tram' ? 100000 : 10000),
    );
    scan(
      r'(\d+(?:[.,]\d+)*) ?(?:k|nghin|ngan|canh)',
      (m) => (number(m.group(1)!) * 1000).round(),
    );
    scan(
      r'(\d{1,3}(?:[.,]\d{3})+|\d{4,12})(?: ?(?:dong|vnd|d))?',
      (m) => number(m.group(1)!).round(),
    );
    return found.where((v) => v > 0 && v <= 999999999999).toList();
  }

  /// "mẹ cho" là tiền vào, "cho mẹ" là tiền ra; từ giống nhau nên phải xét thứ
  /// tự, mô hình đếm từ dễ nhầm. null khi câu không thuộc dạng này.
  bool? tienVao() {
    const who = 'ba|bo|me|ong|ba ngoai|ba noi|anh|chi|em|ban|co|chu|di|cau|bac';
    const give = 'cho|gui|bieu|tang|tra|mung';
    if (RegExp('^(?:(?:hom|sang|toi) (?:nay|qua) )?(?:$give) (?:$who)(?![a-z])')
        .hasMatch(_s)) {
      return false;
    }
    if (RegExp(
      '^(?:(?:hom|sang|toi) (?:nay|qua) )?(?:$who) (?:moi |vua )?(?:$give)(?![a-z])',
    ).hasMatch(_s)) {
      return true;
    }
    return null;
  }

  /// Phần chữ còn lại sau khi bỏ ngày, giờ, tiền và lời nhờ ghi.
  String ten() {
    final keep = List.filled(goc.length, true);
    for (final (start, end) in _used) {
      keep.fillRange(start, end, false);
    }
    var text = [for (var i = 0; i < goc.length; i++) keep[i] ? goc[i] : ' ']
        .join()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    const lead = [
      '(?:e|ê|oi|a|nha|roi)',
      '(?:hay |nho |dung quen )?nhac(?: nho)?',
      '(?:ghi|them|luu|nhap|tao|dat|len|quet)(?: (?:lai|giup|gium|ho|moi))?(?= )',
      '(?:khoan chi|khoan thu|chi tieu|thu nhap|tien vao|cong viec|viec|lich|khoan|chi|thu)(?: moi)?(?= |\$)',
      '(?:tao|minh|toi|em|may)',
      '(?:vua|moi|phai|can|het|mat|ton|vao|luc|cho)',
      '(?:nhan)(?= )',
    ];
    final leading = RegExp('^(?:${lead.join('|')})(?![a-z])[ ,:]*');
    final trailing = RegExp(
      '[ ,.:]*(?<![a-z])(?:het|mat|ton|gia|ve|duoc|luc|vao|nha|nhe|di|voi|roi|la|cho tao|cho minh)\$',
    );
    for (var turn = 0; turn < 12; turn++) {
      final s = boDau(text);
      final head = leading.firstMatch(s);
      if (head != null && head.end > 0) {
        text = text.substring(head.end).trim();
        continue;
      }
      final tail = trailing.firstMatch(s);
      if (tail == null) break;
      text = text.substring(0, tail.start).trim();
    }
    text = text.replaceAll(RegExp(r'^[\s,.:;-]+|[\s,.:;-]+$'), '');
    if (text.isEmpty) return '';
    final name = text[0].toUpperCase() + text.substring(1);
    return name.length <= 80 ? name : name.substring(0, 80).trim();
  }

  bool co(String pattern) =>
      RegExp('(?<![a-z])(?:$pattern)(?![a-z])').hasMatch(_s);
}

// ---------------------------------------------------------------------------
// 3. Trả lời
// ---------------------------------------------------------------------------

class FinAiAssistant implements AssistantService {
  FinAiAssistant({
    required this.tasks,
    this.finance,
    this.jars,
    this.writer,
    this.editor,
    this.createTask,
    this.now = DateTime.now,
    Random? random,
  }) : _random = random ?? Random();

  final TaskReader tasks;
  final DashboardReader? finance;
  final JarRepository? jars;
  final ExpenseWriter? writer;
  final TransactionEditor? editor;
  final Future<Result<Task>> Function(TaskDraft draft)? createTask;
  final DateTime Function() now;
  final Random _random;

  /// Dưới mức này AI hỏi lại thay vì đoán.
  static const nguongTin = 0.3;

  static const _help =
      'Mình xem được số dư, chi tiêu, tiền vào, hũ, công việc và tiến độ. '
      'Mình cũng ghi khoản hoặc tạo việc giúp bạn. Thử nói: “trà sữa 45k” hoặc “nhắc mai 8h nộp báo cáo”.';

  @override
  Stream<AssistantEvent> reply(AssistantRequest request) async* {
    // yield* đẩy thẳng lỗi ra ngoài, try không bắt được, nên gom xong mới phát.
    try {
      final events = await _reply(request).toList();
      yield* Stream.fromIterable(events);
    } on FinanceRuleException catch (error) {
      yield _error(error.message);
    } catch (_) {
      yield _error('Chưa đọc được dữ liệu. Kiểm tra mạng rồi thử lại nhé.');
    }
  }

  AssistantError _error(String message) => AssistantError(
    AppFailure(code: AppFailureCode.unavailable, message: message),
  );

  String _pick(List<String> choices) =>
      choices[_random.nextInt(choices.length)];

  Stream<AssistantEvent> _reply(AssistantRequest request) async* {
    final time = now().toLocal();
    final info = TachThongTin(request.text, time);
    final guess = BoHieuYDinh().doan(request.text);
    if (guess.xacSuat < nguongTin) {
      yield AssistantText('Mình chưa hiểu ý bạn lắm. $_help');
      yield const AssistantDone();
      return;
    }
    switch (guess.ten) {
      case 'so_du':
        yield AssistantText(await _balance(time));
      case 'chi_tieu':
        yield AssistantText(await _money(info, time, income: false));
      case 'thu_nhap':
        yield AssistantText(await _money(info, time, income: true));
      case 'hu':
        yield AssistantText(await _jars(info));
      case 'xem_viec' || 'tien_do':
        yield* _tasks(request, info, progress: guess.ten == 'tien_do');
      case 'ghi_chi' || 'ghi_thu':
        final income = info.tienVao() ?? guess.ten == 'ghi_thu';
        yield* _record(request.text, info, time, income);
      case 'tao_viec':
        yield* _createTask(info, time);
      case 'chao':
        final thanks = info.co('cam on|cam on ban|tks|thanks|thank you');
        yield AssistantText(
          thanks
              ? _pick([
                  'Có gì đâu nè!',
                  'Không có chi nha!',
                  'Cần gì cứ hỏi mình nha.',
                ])
              : '${_pick(['Chào bạn!', 'Mình đây nè!', 'Hế lô!'])} $_help',
        );
      default:
        yield AssistantText(
          '${_pick(['Cái này ngoài khả năng của mình rồi.', 'Mình chỉ lo chuyện tiền và công việc thôi.', 'Câu này mình chưa trả lời được.'])} $_help',
        );
    }
    yield const AssistantDone();
  }

  Future<DashboardOverview> _overview(DateTime month) async {
    final reader = finance;
    if (reader == null) {
      throw const FinanceRuleException('Chưa kết nối sổ thu chi.');
    }
    final data = await reader
        .watchOverview(DateTime(month.year, month.month))
        .first
        .timeout(const Duration(seconds: 25));
    // Không trả lời bằng số liệu mẫu như thể là tiền thật.
    if (data.isDemo && !data.isPersistent) throw StateError('demo');
    return data;
  }

  Future<String> _balance(DateTime time) async {
    final balance = formatVnd((await _overview(time)).balance);
    return _pick([
      'Bạn còn $balance.',
      'Số dư hiện tại là $balance nha.',
      'Trong ví đang có $balance.',
    ]);
  }

  Future<List<DashboardTransaction>> _transactions(KhoangNgay range) async {
    final rows = <DashboardTransaction>[];
    var month = DateTime(range.start.year, range.start.month);
    while (month.isBefore(range.end)) {
      rows.addAll((await _overview(month)).transactions);
      month = DateTime(month.year, month.month + 1);
    }
    return rows
        .where(
          (t) =>
              !t.occurredAt.toLocal().isBefore(range.start) &&
              t.occurredAt.toLocal().isBefore(range.end),
        )
        .toList()
      ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
  }

  static const _categoryNames = {
    FinanceCategory.food: 'Ăn uống',
    FinanceCategory.transport: 'Di chuyển',
    FinanceCategory.shopping: 'Mua sắm',
    FinanceCategory.education: 'Học tập',
    FinanceCategory.housing: 'Nhà ở',
    FinanceCategory.other: 'Khác',
  };

  FinanceCategory? _category(TachThongTin info) {
    if (info.co('an uong|an|do an')) return FinanceCategory.food;
    if (info.co('di lai|xang|xang xe|di chuyen')) {
      return FinanceCategory.transport;
    }
    if (info.co('mua sam|quan ao')) return FinanceCategory.shopping;
    if (info.co('hoc|hoc hanh|hoc tap')) return FinanceCategory.education;
    if (info.co('nha|tien nha|tro')) return FinanceCategory.housing;
    return null;
  }

  Future<String> _money(
    TachThongTin info,
    DateTime time, {
    required bool income,
  }) async {
    final range =
        info.ngay() ??
        KhoangNgay(
          DateTime(time.year, time.month),
          DateTime(time.year, time.month + 1),
          'tháng này',
        );
    final category = income ? null : _category(info);
    final rows = (await _transactions(range))
        .where((t) => income ? t.amount > 0 : t.amount < 0)
        .where((t) => category == null || t.category == category)
        .toList();
    final label = category == null ? '' : ' cho ${_categoryNames[category]}';
    final when = range.ten[0].toUpperCase() + range.ten.substring(1);
    if (rows.isEmpty) {
      return income
          ? '$when chưa ghi khoản tiền vào nào.'
          : '$when chưa ghi khoản chi nào$label.';
    }
    final total = income
        ? rows.fold(0, (sum, t) => sum + t.amount)
        : expenseInRange(rows, range.start, range.end);
    final money = formatVnd(total);
    final lines = <String>[
      if (income)
        _pick([
          '$when có $money tiền vào, ${rows.length} khoản.',
          '$when bạn nhận được $money.',
        ])
      else
        _pick([
          '$when bạn chi $money$label, ${rows.length} khoản.',
          '$when bay $money$label rồi nha.',
        ]),
    ];
    if (!income && category == null) {
      final groups = <FinanceCategory, int>{};
      for (final t in rows) {
        groups[t.category] = (groups[t.category] ?? 0) - t.amount;
      }
      final top = groups.entries.reduce((a, b) => a.value >= b.value ? a : b);
      lines.add(
        'Nhiều nhất là ${_categoryNames[top.key]}: ${formatVnd(top.value)} '
        '(${(top.value * 100 / total).round()}%).',
      );
    }
    final biggest = [...rows]
      ..sort((a, b) => b.amount.abs().compareTo(a.amount.abs()));
    for (final t in biggest.take(3)) {
      lines.add('• ${t.title}: ${formatVnd(t.amount.abs())}');
    }
    if (rows.length > 3) lines.add('Còn ${rows.length - 3} khoản khác.');
    return lines.join('\n');
  }

  static const _jarWords = {
    'thiet yeu': 'thiet yeu|an uong|sinh hoat',
    'tiet kiem': 'tiet kiem|de danh|dai han',
    'giao duc': 'giao duc|hoc|hoc tap|hoc hanh',
    'huong thu': 'huong thu|giai tri|choi',
    'dau tu': 'dau tu|tu do tai chinh',
    'cho di': 'cho di|thien nguyen|tu thien',
  };

  Future<String> _jars(TachThongTin info) async {
    final repository = jars;
    if (repository == null) return 'Chưa kết nối các hũ.';
    final data = await repository.watchJars().first.timeout(
      const Duration(seconds: 25),
    );
    if (!data.isPersistent) throw StateError('demo');
    final all = data.jars.where((jar) => !jar.isDeleted).toList();
    if (all.isEmpty) return 'Bạn chưa có hũ nào.';
    final wanted = all.where((jar) {
      final title = boDau(jar.title);
      return _jarWords.entries.any(
            (e) => title.contains(e.key) && info.co(e.value),
          ) ||
          info.co(RegExp.escape(title.replaceFirst('hu ', '')));
    }).toList();
    final shown = wanted.isEmpty ? all : wanted;
    final lines = [
      for (final jar in shown)
        '• ${jar.title}: còn ${formatVnd(jar.remainingAmount)}'
            '${jar.spentAmount > 0 ? ', đã chi ${formatVnd(jar.spentAmount)}' : ''}',
    ];
    final empty = shown.every((j) => j.availableFunds == 0);
    return [
      if (wanted.isEmpty) 'Các hũ của bạn:',
      ...lines,
      if (empty) 'Bạn chưa chia tiền vào hũ. Vào mục Hũ để phân bổ nha.',
    ].join('\n');
  }

  Stream<AssistantEvent> _tasks(
    AssistantRequest request,
    TachThongTin info, {
    required bool progress,
  }) async* {
    final range = info.ngay();
    final query = range == null
        ? request.query
        : TaskQuery(start: range.start, end: range.end);
    final result = await tasks.getTasks(query);
    if (result case Failure<List<TaskDto>>(:final failure)) {
      yield AssistantError(failure);
      return;
    }
    final all = (result as Success<List<TaskDto>>).value;
    String day(DateTime d) => '${d.day}/${d.month}';
    final last = query.end.toLocal().subtract(const Duration(minutes: 1));
    final start = query.start.toLocal();
    final when =
        range?.ten ??
        (day(start) == day(last)
            ? 'ngày ${day(start)}'
            : 'từ ${day(start)} đến ${day(last)}');
    if (progress) {
      final done = all.where((t) => t.status == TaskStatus.completed).length;
      yield AssistantText(
        all.isEmpty
            ? 'Chưa có công việc nào $when.'
            : 'Tiến độ $when: xong $done/${all.length} việc '
                  '(${(done * 100 / all.length).round()}%). '
                  '${done == all.length ? 'Giỏi ghê, xong hết rồi!' : 'Còn ${all.length - done} việc nữa.'}',
      );
      return;
    }
    final highOnly = info.co('uu tien|uu tien cao|gap|quan trong');
    final rows = highOnly
        ? all.where((t) => t.priority == TaskPriority.high).toList()
        : all;
    if (rows.isEmpty) {
      yield AssistantText(
        highOnly
            ? 'Không có việc ưu tiên cao $when.'
            : _pick([
                'Chưa có việc nào $when, nghỉ ngơi thôi.',
                'Lịch $when đang trống nha.',
              ]),
      );
      return;
    }
    String two(int v) => v.toString().padLeft(2, '0');
    yield AssistantText(
      [
        'Bạn có ${rows.length} việc${highOnly ? ' ưu tiên cao' : ''} $when:',
        for (final t in rows.take(8))
          '• ${t.status == TaskStatus.completed ? '✓ ' : ''}'
              '${two(t.startAt.toLocal().hour)}:${two(t.startAt.toLocal().minute)} ${t.title}',
        if (rows.length > 8) 'Còn ${rows.length - 8} việc khác.',
      ].join('\n'),
    );
  }

  Stream<AssistantEvent> _record(
    String text,
    TachThongTin info,
    DateTime time,
    bool income,
  ) async* {
    final canWrite = income ? editor != null : writer != null;
    if (!canWrite) {
      yield const AssistantText('Chưa kết nối sổ nên mình chưa ghi được.');
      return;
    }
    final amounts = info.soTien();
    if (amounts.length != 1) {
      yield AssistantText(
        amounts.isEmpty
            ? 'Khoản này bao nhiêu tiền? Bạn nói cả câu giúp mình, ví dụ “${income ? 'mẹ cho 200k' : 'trà sữa 45k'}”.'
            : 'Mình thấy nhiều số tiền quá. Bạn nói từng khoản một nha.',
      );
      return;
    }
    final day = info.ngay();
    final date = day?.start ?? DateTime(time.year, time.month, time.day);
    if (day != null &&
        (day.end.difference(day.start).inHours > 25 || date.isAfter(time))) {
      yield const AssistantText(
        'Bạn cho mình ngày cụ thể, từ hôm nay trở về trước nha.',
      );
      return;
    }
    final at = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    final name = info.ten();
    final title = name.isEmpty ? (income ? 'Khoản thu' : 'Khoản chi') : name;
    final category = income ? FinanceCategory.other : classifyBankExpense(text);
    final amount = amounts.single;
    final draft = ExpenseDraft(
      title: title,
      amount: amount,
      category: category,
      occurredAt: at,
      requestId: newRequestId(),
    );
    final detail = [
      title,
      '${income ? '+' : '-'}${formatVnd(amount)}',
      if (!income) _categoryNames[category]!,
      '${at.day}/${at.month}/${at.year}',
    ].join(' · ');
    yield AssistantText(
      'Mình ghi khoản ${income ? 'thu' : 'chi'} này nha?\n$detail',
    );
    yield AssistantAction(
      label: income ? 'Ghi khoản thu' : 'Ghi khoản chi',
      run: () async {
        await (income
            ? editor!.recordIncome(draft)
            : writer!.recordExpense(draft));
        return 'Đã ghi: $detail';
      },
    );
  }

  Stream<AssistantEvent> _createTask(TachThongTin info, DateTime time) async* {
    final create = createTask;
    if (create == null) {
      yield const AssistantText(
        'Chưa kết nối công việc nên mình chưa tạo được.',
      );
      return;
    }
    final hour = info.gio();
    final day = info.ngay();
    if (day != null && day.end.difference(day.start).inHours > 25) {
      yield const AssistantText(
        'Bạn muốn đặt vào ngày nào? Cho mình ngày cụ thể nha.',
      );
      return;
    }
    final base = day?.start ?? DateTime(time.year, time.month, time.day);
    final (h, m) = hour ?? (8, 0);
    var start = DateTime(base.year, base.month, base.day, h, m);
    if (day == null && !start.isAfter(time)) {
      start = DateTime(base.year, base.month, base.day + 1, h, m);
    }
    final title = info.ten();
    if (title.isEmpty) {
      yield const AssistantText(
        'Việc gì vậy bạn? Nói cả câu giúp mình, ví dụ “nhắc mai 8h nộp báo cáo”.',
      );
      return;
    }
    if (start.isBefore(time)) {
      yield const AssistantText('Giờ đó qua rồi. Bạn chọn giờ khác nha.');
      return;
    }
    final draft = TaskDraft(
      title: title,
      startAt: start,
      endAt: start.add(const Duration(hours: 1)),
      requestId: newUuidV4(),
    );
    String two(int v) => v.toString().padLeft(2, '0');
    final detail =
        '$title · ${two(h)}:${two(m)} ngày ${start.day}/${start.month}/${start.year}';
    yield AssistantText(
      'Mình tạo việc này nha?\n$detail'
      '${hour == null ? '\nBạn chưa nói giờ nên mình để 8:00.' : ''}',
    );
    yield AssistantAction(
      label: 'Tạo công việc',
      run: () async {
        final result = await create(draft);
        if (result case Failure<Task>(:final failure)) {
          throw FinanceRuleException(failure.message);
        }
        return 'Đã tạo: $detail\nMuốn máy nhắc đúng giờ, bạn mở việc này và bật Nhắc việc nha.';
      },
    );
  }
}
