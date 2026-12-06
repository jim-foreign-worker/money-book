// Swift Reconcile/MerchantRule.swift 이식.
import 'package:uuid/uuid.dart';

import 'bank_statement.dart';

/// 가맹점 분류 사전 한 줄. 은행 상세내용(베트남어 POS 문자열)에 패턴이 모두 들어 있으면 해당한다.
/// 사용자가 추가·수정할 수 있도록 값 타입으로 두고 앱이 저장한다.
class MerchantRule {
  MerchantRule({String? id, required this.pattern, required this.category, required this.isCompanyExpenseCandidate})
      : id = id ?? const Uuid().v4();

  final String id;

  /// '+'로 이은 토큰이 모두 들어 있어야 한다(대소문자 무시). 예: "MOCA.,CORP + TID 31000010"
  final String pattern;
  final String category;

  /// 회사 경비 후보(교통·식대 등). 은행에만 있는 지출을 '누락' 대신 '청구 안 한 경비'로 안내한다.
  final bool isCompanyExpenseCandidate;

  List<String> get tokens =>
      pattern.split('+').map((t) => trimSpaces(t).toUpperCase()).where((t) => t.isNotEmpty).toList();

  bool matches(String text) {
    final upper = text.toUpperCase();
    final tokens = this.tokens;
    return tokens.isNotEmpty && tokens.every(upper.contains);
  }

  static MerchantRule? match(StatementRow row, List<MerchantRule> rules) {
    final text = '${row.counterparty} ${row.detail}';
    for (final rule in rules) {
      if (rule.matches(text)) return rule;
    }
    return null;
  }

  /// Swift Codable 과 같은 키.
  Map<String, Object?> toJson() => {
        'id': id,
        'pattern': pattern,
        'category': category,
        'isCompanyExpenseCandidate': isCompanyExpenseCandidate,
      };

  factory MerchantRule.fromJson(Map<String, Object?> json) => MerchantRule(
        id: json['id'] as String,
        pattern: json['pattern'] as String,
        category: json['category'] as String,
        isCompanyExpenseCandidate: json['isCompanyExpenseCandidate'] as bool,
      );

  @override
  bool operator ==(Object other) =>
      other is MerchantRule &&
      other.id == id &&
      other.pattern == pattern &&
      other.category == category &&
      other.isCompanyExpenseCandidate == isCompanyExpenseCandidate;

  @override
  int get hashCode => Object.hash(id, pattern, category, isCompanyExpenseCandidate);

  /// 2026년 8~11월 수작업 대사에서 쓰던 사전(기획 문서 '가맹점 분류 사전').
  static final List<MerchantRule> defaults = List.unmodifiable([
    MerchantRule(pattern: 'MOCA.,CORP + TID 31000002', category: 'MOCA 환불 전표', isCompanyExpenseCandidate: false),
    MerchantRule(pattern: 'MOCA.,CORP + TID 31000010', category: 'Grab 교통비', isCompanyExpenseCandidate: true),
    MerchantRule(pattern: 'MPGS BEGROUP', category: '교통비', isCompanyExpenseCandidate: true),
    MerchantRule(pattern: '.OP*Green SM', category: '교통비 (Green SM 택시)', isCompanyExpenseCandidate: true),
    MerchantRule(pattern: 'PY-VCB-STA', category: '면접비', isCompanyExpenseCandidate: true),
    MerchantRule(pattern: 'PAYOO-POPEYES', category: '식대·다과', isCompanyExpenseCandidate: true),
    MerchantRule(pattern: 'PAYOO-HIGHLANDS', category: '식대·다과', isCompanyExpenseCandidate: true),
    MerchantRule(pattern: 'PAYOO-KOI', category: '식대·다과', isCompanyExpenseCandidate: true),
    MerchantRule(pattern: 'PAYOO MCDONALDS', category: '식대·다과', isCompanyExpenseCandidate: true),
    MerchantRule(pattern: 'PAYOO PIZZA4PS', category: '식대·다과', isCompanyExpenseCandidate: true),
    MerchantRule(pattern: 'KFC', category: '식대', isCompanyExpenseCandidate: true),
    MerchantRule(pattern: 'DAYMAKER COFFEE BEAN', category: '커피·다과', isCompanyExpenseCandidate: true),
    MerchantRule(pattern: 'PAYOO-MRDIYHN', category: 'MR.DIY 사무용품', isCompanyExpenseCandidate: true),
    MerchantRule(pattern: 'SHOPEEPAY', category: '온라인 구매', isCompanyExpenseCandidate: false),
    MerchantRule(pattern: 'SHOPEE-VIETNAM', category: '온라인 구매', isCompanyExpenseCandidate: false),
    MerchantRule(pattern: 'K MARKET', category: '생활·식료품', isCompanyExpenseCandidate: false),
    MerchantRule(pattern: 'GS25', category: '생활·식료품', isCompanyExpenseCandidate: false),
    MerchantRule(pattern: 'MEAT FARM', category: '생활·식료품', isCompanyExpenseCandidate: false),
    MerchantRule(pattern: 'VNPAY*WINCOMMERCE', category: '생활·식료품', isCompanyExpenseCandidate: false),
    MerchantRule(pattern: 'LOTTE MALL', category: '생활·식료품', isCompanyExpenseCandidate: false),
    MerchantRule(pattern: 'Tra lai so du', category: '이자소득', isCompanyExpenseCandidate: false),
    MerchantRule(pattern: 'HOAN TRA', category: 'MOCA 환불', isCompanyExpenseCandidate: false),
    MerchantRule(pattern: 'TRA SOAT', category: '카드 매입 취소', isCompanyExpenseCandidate: false),
    MerchantRule(pattern: 'transfer + BNK', category: '경비정산 입금', isCompanyExpenseCandidate: false),
  ]);
}
