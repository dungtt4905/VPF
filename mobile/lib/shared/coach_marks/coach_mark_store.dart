import 'package:shared_preferences/shared_preferences.dart';

/// Ghi nhớ trên máy hướng dẫn nào đã xem và người dùng đã bấm "Bỏ qua tất cả" chưa.
///
/// Khi chưa gọi [load] (vd. trong widget test) thì không hướng dẫn nào tự chạy.
class CoachMarkStore {
  CoachMarkStore._();
  static final instance = CoachMarkStore._();

  static const _seenKey = 'coach_marks_seen';
  static const _skippedKey = 'coach_marks_skipped';

  SharedPreferences? _prefs;
  Set<String> _seen = {};
  bool _skipped = false;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _seen = {...?prefs.getStringList(_seenKey)};
      _skipped = prefs.getBool(_skippedKey) ?? false;
      _prefs = prefs;
    } catch (_) {
      // Không đọc được bộ nhớ máy: tắt tự chạy, nút "?" vẫn dùng được.
      _prefs = null;
    }
  }

  bool isSeen(String id) => _seen.contains(id);

  bool shouldAutoRun(String id) => _prefs != null && !_skipped && !_seen.contains(id);

  // Cập nhật bộ nhớ trong ngay lập tức, phần ghi xuống máy chạy sau.
  Future<void> markSeen(Iterable<String> ids) async {
    _seen.addAll(ids);
    await _prefs?.setStringList(_seenKey, _seen.toList());
  }

  Future<void> skipAll() async {
    _skipped = true;
    await _prefs?.setBool(_skippedKey, true);
  }
}
