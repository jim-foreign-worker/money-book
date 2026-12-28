import '../core/records.dart';
import '../core/text_search.dart';
import 'models.dart';

/// 전에 쓴 거래 내용 하나.
class ContentSuggestion {
  ContentSuggestion._(this.content);

  final String content;

  /// 쓴 횟수와 마지막으로 쓴 날.
  int count = 0;
  int lastDay = 0;

  /// 이 내용에 가장 많이 쓴 분류(같으면 최근 것). 늘 미분류였으면 null.
  String? categoryId;

  final _categories = <String, (int count, int lastDay)>{};
}

/// 지난 거래의 내용과 그때의 분류. 내용 칸의 자동완성과 분류 자동 선택에 쓴다.
class ContentSuggestions {
  /// [kind] 거래만 모은다. 자동으로 적힌 수수료는 사용자가 쓴 말이 아니라 뺀다. [hasCategory] 는 지금도 있는 분류인가.
  factory ContentSuggestions(Iterable<Txn> items, TransactionKind kind, {required bool Function(String id) hasCategory}) {
    final found = <String, ContentSuggestion>{};
    for (final t in items) {
      final content = t.content.trim();
      if (content.isEmpty || t.kind != kind || t.feeFor != null) continue;
      final s = found.putIfAbsent(content, () => ContentSuggestion._(content));
      s.count++;
      if (t.day.dayNumber > s.lastDay) s.lastDay = t.day.dayNumber;
      final c = t.categoryId;
      if (c == null || !hasCategory(c)) continue;
      final (n, last) = s._categories[c] ?? (0, 0);
      s._categories[c] = (n + 1, t.day.dayNumber > last ? t.day.dayNumber : last);
    }
    for (final s in found.values) {
      (int, int)? best;
      for (final MapEntry(:key, :value) in s._categories.entries) {
        if (best == null || value.$1 > best.$1 || (value.$1 == best.$1 && value.$2 > best.$2)) {
          best = value;
          s.categoryId = key;
        }
      }
    }
    return ContentSuggestions._(found);
  }

  ContentSuggestions._(this._byContent);

  final Map<String, ContentSuggestion> _byContent;

  /// 정확히 같은 내용으로 쓴 적이 있으면 그때의 분류.
  String? categoryOf(String content) => _byContent[content.trim()]?.categoryId;

  /// [query] 에 맞는 내용. 앞에서부터 맞는 것 → 많이 쓴 것 → 최근 것 순. 이미 다 쓴 말 하나뿐이면 보여 줄 것이 없다.
  List<ContentSuggestion> matching(String query, {int limit = 5}) {
    final hits = <(bool, ContentSuggestion)>[];
    for (final s in _byContent.values) {
      final m = findMatch(s.content, query);
      if (m != null) hits.add((m.start == 0, s));
    }
    hits.sort((a, b) {
      if (a.$1 != b.$1) return a.$1 ? -1 : 1;
      final n = b.$2.count.compareTo(a.$2.count);
      if (n != 0) return n;
      final d = b.$2.lastDay.compareTo(a.$2.lastDay);
      return d != 0 ? d : a.$2.content.compareTo(b.$2.content);
    });
    if (hits.length == 1 && hits.single.$2.content == query.trim()) return const [];
    return [for (final h in hits.take(limit)) h.$2];
  }
}
