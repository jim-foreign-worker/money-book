// Swift Reconcile/RefundOffsetter.swift 이식.
// (BankStatement.merged 는 bank_statement.dart 에 있다.)
import 'package:decimal/decimal.dart';

import 'bank_statement.dart';

/// 상계 후 남는 한 줄. 은행 원본 행 그대로이거나(부분환불은) 순액으로 바꾼 줄.
class CleanLine {
  CleanLine({required this.row, required this.mergedRowIDs, Decimal? cleanBalance})
      : cleanBalance = cleanBalance ?? Decimal.zero;

  int get id => row.id;
  final StatementRow row;

  /// 부분환불로 순액이 됐으면 원래 결제·환불 행 번호.
  final List<int> mergedRowIDs;

  /// 정리 잔액(INV4): 기초잔액에서 시작해 남은 줄만으로 다시 계산한 잔액.
  Decimal cleanBalance;
}

enum OffsetRule {
  /// R1 부분 환불 합산.
  partialRefund('R1'),

  /// R2 거래번호 동일 쌍.
  sameReference('R2'),

  /// R3 환불 입금 ↔ 직전 같은 금액 출금.
  refund('R3');

  const OffsetRule(this.rawValue);
  final String rawValue;
}

/// 지운 짝과 근거. 사용자는 「왜 사라졌지」를 가장 많이 묻는다.
class OffsetPair {
  const OffsetPair({required this.rule, required this.payment, required this.refund, this.net});

  final OffsetRule rule;
  final StatementRow payment;
  final StatementRow refund;

  /// 부분환불의 남은 순 지출.
  final Decimal? net;

  String get reason => switch (rule) {
        OffsetRule.partialRefund => '결제 직후 같은 날 부분 환불 → 순액으로 합침',
        OffsetRule.sameReference => '거래번호가 같은 결제·취소 쌍',
        OffsetRule.refund => payment.tradeDay != null && payment.tradeDay == refund.tradeDay
            ? '환불 입금 ↔ 같은 실거래일·같은 금액 결제'
            : '환불 입금 ↔ 직전 같은 금액 결제',
      };
}

class OffsetResult {
  const OffsetResult({
    required this.opening,
    required this.lines,
    required this.pairs,
    required this.unmatchedRefunds,
    required this.bankClosing,
  });

  final Decimal opening;
  final List<CleanLine> lines;
  final List<OffsetPair> pairs;

  /// 원 결제를 못 찾은 환불(경고).
  final List<StatementRow> unmatchedRefunds;

  /// 은행이 찍은 기말잔액.
  final Decimal bankClosing;

  Decimal get totalDeposit => lines.fold(Decimal.zero, (s, l) => s + l.row.deposit);
  Decimal get totalWithdrawal => lines.fold(Decimal.zero, (s, l) => s + l.row.withdrawal);
  Decimal get cleanClosing => opening + totalDeposit - totalWithdrawal;

  /// INV1: 반드시 0이어야 한다.
  Decimal get difference => cleanClosing - bankClosing;
  List<CleanLine> get remainingDeposits => lines.where((l) => l.row.deposit > Decimal.zero).toList();
  List<CleanLine> get expenses => lines.where((l) => l.row.withdrawal > Decimal.zero).toList();
}

/// R1 → R2 → R3 순서로 결제·환불을 상계한다. 정밀한 규칙이 먼저 돌아야 같은 금액 후보를 엉뚱하게 뺏지 않는다.
/// 모든 제거는 같은 금액의 짝과 함께 일어나므로(INV2) 정리 후 잔액은 은행 기말잔액과 같다.
abstract final class RefundOffsetter {
  /// 환불 입금으로 보는 상세내용 머리말.
  static const refundPrefixes = ['HOAN TRA', 'TRA SOAT'];

  static bool isRefund(StatementRow row) {
    if (!(row.deposit > Decimal.zero)) return false;
    final detail = foldDiacritics(row.detail.toUpperCase());
    return refundPrefixes.any((p) => detail.startsWith(p) || detail.contains(' $p')) ||
        (detail.contains('TRA SOAT') && (detail.contains('CREDIT') || detail.contains('REV')));
  }

  static OffsetResult offset(BankStatement statement) {
    final rows = statement.rows;
    final removed = <int>{};
    final replaced = <int, CleanLine>{};
    final pairs = <OffsetPair>[];

    // R1 부분 환불: 결제 바로 다음 행이 같은 날 더 작은 환불.
    for (var i = 0; i + 1 < rows.length; i++) {
      final payment = rows[i], refund = rows[i + 1];
      if (!(payment.withdrawal > Decimal.zero &&
          isRefund(refund) &&
          refund.postedDay == payment.postedDay &&
          refund.deposit < payment.withdrawal &&
          !removed.contains(payment.id))) {
        continue;
      }
      final net = payment.withdrawal - refund.deposit;
      replaced[payment.id] = CleanLine(row: payment.copyWith(withdrawal: net), mergedRowIDs: [payment.id, refund.id]);
      removed.add(refund.id);
      pairs.add(OffsetPair(rule: OffsetRule.partialRefund, payment: payment, refund: refund, net: net));
    }
    bool consumed(StatementRow row) => removed.contains(row.id) || replaced.containsKey(row.id);

    // R2 거래번호가 정확히 2행이고 같은 금액의 출금·입금.
    final byReference = <String, List<StatementRow>>{};
    for (final row in rows) {
      if (row.baseReference.isEmpty) continue;
      byReference.putIfAbsent(row.baseReference, () => []).add(row);
    }
    final groups = byReference.values.toList()..sort((a, b) => a[0].id.compareTo(b[0].id));
    for (final group in groups) {
      if (group.length != 2) continue;
      final a = group[0], b = group[1];
      if (consumed(a) || consumed(b)) continue;
      final (StatementRow, StatementRow)? pair = a.withdrawal > Decimal.zero && b.deposit == a.withdrawal
          ? (a, b)
          : b.withdrawal > Decimal.zero && a.deposit == b.withdrawal
              ? (b, a)
              : null;
      if (pair == null) continue;
      final (payment, refund) = pair;
      removed.addAll([payment.id, refund.id]);
      pairs.add(OffsetPair(rule: OffsetRule.sameReference, payment: payment, refund: refund));
    }

    // R3 환불 입금 ↔ 그 이전의 같은 금액 출금. 실거래일이 같은 것 우선, 그다음 가장 가까운 직전.
    final unmatched = <StatementRow>[];
    for (final refund in rows) {
      if (!isRefund(refund) || consumed(refund)) continue;
      final candidates =
          rows.where((r) => r.id < refund.id && r.withdrawal == refund.deposit && !consumed(r)).toList();
      final sameDay =
          candidates.lastWhereOrNull((r) => refund.tradeDay != null && r.tradeDay == refund.tradeDay);
      final payment = sameDay ?? (candidates.isEmpty ? null : candidates.last);
      if (payment == null) {
        unmatched.add(refund);
        continue;
      }
      removed.addAll([payment.id, refund.id]);
      pairs.add(OffsetPair(rule: OffsetRule.refund, payment: payment, refund: refund));
    }

    final lines = <CleanLine>[];
    var balance = statement.opening;
    for (final row in rows) {
      if (removed.contains(row.id)) continue;
      final line = replaced[row.id] ?? CleanLine(row: row, mergedRowIDs: []);
      balance += line.row.deposit - line.row.withdrawal;
      line.cleanBalance = balance;
      lines.add(line);
    }
    // 결제 행 번호 순(같으면 추가된 순서 유지).
    final sortedPairs = pairs.asMap().entries.toList()
      ..sort((x, y) {
        final c = x.value.payment.id.compareTo(y.value.payment.id);
        return c != 0 ? c : x.key.compareTo(y.key);
      });
    return OffsetResult(
      opening: statement.opening,
      lines: lines,
      pairs: sortedPairs.map((e) => e.value).toList(),
      unmatchedRefunds: unmatched,
      bankClosing: statement.closing,
    );
  }

  /// Swift `folding(options: .diacriticInsensitive)` 대용. 대문자로 바꾼 뒤 부르는 것을 전제로
  /// 베트남어·라틴 악센트 대문자를 기본 글자로 바꾼다. 'Đ' 는 결합 기호가 아니라 Swift 처럼 그대로 둔다.
  static String foldDiacritics(String text) {
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      // 결합 발음 기호(U+0300–U+036F)는 버린다.
      if (rune >= 0x0300 && rune <= 0x036F) continue;
      buffer.write(_foldMap[ch] ?? ch);
    }
    return buffer.toString();
  }

  static final Map<String, String> _foldMap = () {
    const groups = {
      'A': 'ÀÁÂÃÄÅĀĂĄẠẢẤẦẨẪẬẮẰẲẴẶ',
      'C': 'ÇĆĈĊČ',
      'E': 'ÈÉÊËĒĔĖĘĚẸẺẼẾỀỂỄỆ',
      'I': 'ÌÍÎÏĨĪĬĮİỈỊ',
      'N': 'ÑŃŅŇ',
      'O': 'ÒÓÔÕÖŌŎŐƠỌỎỐỒỔỖỘỚỜỞỠỢ',
      'U': 'ÙÚÛÜŨŪŬŮŰŲƯỤỦỨỪỬỮỰ',
      'Y': 'ÝŸŶỲỴỶỸ',
      'S': 'ŚŜŞŠ',
      'Z': 'ŹŻŽ',
    };
    final map = <String, String>{};
    groups.forEach((base, chars) {
      for (final rune in chars.runes) {
        map[String.fromCharCode(rune)] = base;
      }
    });
    return map;
  }();
}

extension<T> on List<T> {
  T? lastWhereOrNull(bool Function(T) test) {
    for (var i = length - 1; i >= 0; i--) {
      if (test(this[i])) return this[i];
    }
    return null;
  }
}
