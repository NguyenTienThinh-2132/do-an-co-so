import '../application/bank_drafts.dart';
import 'android_tv3_bridge.dart';

class AndroidBankDraftStore implements BankDraftStore {
  const AndroidBankDraftStore();

  @override
  Future<List<Map<String, Object?>>> list() async {
    final rows = await AndroidTV3Bridge.method.invokeListMethod<Object?>(
      'listBankDrafts',
    );
    return [
      for (final row in rows ?? []) Map<String, Object?>.from(row as Map),
    ];
  }

  @override
  Future<void> stage(Map<String, Object?> draft) =>
      AndroidTV3Bridge.method.invokeMethod<void>('stageBankDraft', draft);

  @override
  Future<void> change(Map<String, Object?> draft, String expected) =>
      AndroidTV3Bridge.method.invokeMethod<void>('changeBankDraft', {
        'draft': draft,
        'expected': expected,
      });
}
