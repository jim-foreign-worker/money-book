import 'package:decimal/decimal.dart';

import '../currency_code.dart';
import '../decimal_text.dart';
import '../local_day.dart';
import '../records.dart';

/// 업로드 항목(F23). Swift `ImportField` 이식. 저장할 때는 [name] 문자열을 쓴다.
enum ImportField {
  date,
  kind,
  amount,
  currency,
  account,
  counterAccount,
  incomingAmount,
  category,
  subcategory,
  content,
  memo,
  tags,

  /// 은행 내역처럼 출금·입금이 열로 나뉜 경우. 금액 열 대신 쓴다(템플릿에는 없다).
  withdrawal,
  deposit;

  /// 열 매핑 화면에 보여 줄 순서(출금·입금은 금액 옆).
  static const List<ImportField> mappingOrder = [
    date, kind, amount, withdrawal, deposit, currency, account, counterAccount, incomingAmount,
    category, subcategory, content, memo, tags,
  ];

  /// 업로드 템플릿·다운로드 파일의 열(순서가 곧 열 순서).
  static const List<ImportField> templateFields = [
    date, kind, amount, currency, account, counterAccount, incomingAmount,
    category, subcategory, content, memo, tags,
  ];

  static ImportField? fromName(String? name) {
    for (final f in values) {
      if (f.name == name) return f;
    }
    return null;
  }

  /// 템플릿 머리글.
  String get title => switch (this) {
        date => '날짜',
        kind => '구분',
        amount => '금액',
        currency => '통화',
        account => '계좌',
        counterAccount => '상대 계좌',
        incomingAmount => '상대 계좌 입금액',
        category => '대분류',
        subcategory => '소분류',
        content => '내용(가맹점)',
        memo => '메모',
        tags => '태그',
        withdrawal => '출금',
        deposit => '입금',
      };

  /// 다른 앱·은행 내역의 머리글도 알아보기 위한 별칭.
  List<String> get aliases => switch (this) {
        date => const ['날짜', '일자', '거래일', '거래일자', '거래일시', '일시', 'date'],
        kind => const ['구분', '유형', '수입/지출', '타입', 'type', 'kind'],
        amount => const ['금액', '거래금액', 'amount'],
        currency => const ['통화', '화폐', 'currency'],
        account => const ['계좌', '자산', '출금계좌', '결제수단', 'account', 'asset'],
        counterAccount => const ['상대 계좌', '상대계좌', '입금계좌', '받는계좌', 'to account', 'counter account'],
        incomingAmount => const ['상대 계좌 입금액', '받은금액', 'incoming amount'],
        category => const ['대분류', '분류', '카테고리', 'category'],
        subcategory => const ['소분류', 'subcategory'],
        content => const ['내용(가맹점)', '내용', '가맹점', '적요', '거래처', 'description', 'payee', 'merchant'],
        memo => const ['메모', '비고', 'memo', 'note'],
        tags => const ['태그', 'tag', 'tags'],
        withdrawal => const ['출금', '출금액', '출금금액', '찾으신금액', '지급', '지급액', 'withdrawal', 'debit'],
        deposit => const ['입금', '입금액', '입금금액', '맡기신금액', 'deposit', 'credit'],
      };
}

/// 열 번호(0부터) ↔ 항목. 사용자가 미리보기 화면에서 고칠 수 있다.
class ColumnMapping {
  ColumnMapping({Map<ImportField, int>? columns}) : columns = {...?columns};

  Map<ImportField, int> columns;

  ColumnMapping copy() => ColumnMapping(columns: columns);

  /// 저장용(JSON). 키는 항목 이름.
  Map<String, int> toJson() => {for (final e in columns.entries) e.key.name: e.value};

  factory ColumnMapping.fromJson(Map<String, dynamic> json) {
    final columns = <ImportField, int>{};
    json.forEach((key, value) {
      final field = ImportField.fromName(key);
      if (field != null && value is int) columns[field] = value;
    });
    return ColumnMapping(columns: columns);
  }

  static ColumnMapping detect(List<String> header) {
    final mapping = ColumnMapping();
    final normalizedHeader = header.map(normalize).toList();
    for (final field in ImportField.values) {
      final aliases = field.aliases.map(normalize).toSet();
      final index = normalizedHeader.indexWhere(aliases.contains);
      if (index >= 0 && !mapping.columns.values.contains(index)) {
        mapping.columns[field] = index;
      }
    }
    // 출금·입금 열이 둘 다 있으면 나뉜 형식으로 본다. 하나만 잡혔으면 오인식일 수 있어 버린다.
    if (mapping.columns[ImportField.withdrawal] != null && mapping.columns[ImportField.deposit] != null) {
      mapping.columns.remove(ImportField.amount);
    } else {
      mapping.columns.remove(ImportField.withdrawal);
      mapping.columns.remove(ImportField.deposit);
    }
    return mapping;
  }

  /// 필수 항목. 금액은 '금액 열' 또는 '출금·입금 열 중 하나 이상'이면 된다.
  static const List<ImportField> requiredFields = [ImportField.date, ImportField.amount, ImportField.account];

  /// 금액을 출금·입금 열로 읽는지.
  bool get usesSplitAmount =>
      columns[ImportField.amount] == null &&
      (columns[ImportField.withdrawal] != null || columns[ImportField.deposit] != null);

  List<ImportField> get missingRequired => requiredFields
      .where((field) => field == ImportField.amount
          ? columns[ImportField.amount] == null && !usesSplitAmount
          : columns[field] == null)
      .toList();

  /// 항목에 열을 지정한다. 한 열은 한 항목에만 쓰므로, 그 열을 쓰던 다른 항목은 해제한다.
  void assign(ImportField field, int? column) {
    if (column == null) {
      columns.remove(field);
      return;
    }
    columns.removeWhere((other, index) => index == column && other != field);
    // 금액 열과 출금·입금 열은 함께 쓰지 않는다.
    switch (field) {
      case ImportField.amount:
        columns.remove(ImportField.withdrawal);
        columns.remove(ImportField.deposit);
      case ImportField.withdrawal || ImportField.deposit:
        columns.remove(ImportField.amount);
      default:
        break;
    }
    columns[field] = column;
  }

  ImportField? fieldForColumn(int column) {
    for (final e in columns.entries) {
      if (e.value == column) return e.key;
    }
    return null;
  }

  static final _whitespace = RegExp(r'\s', unicode: true);

  static String normalize(String text) => text.toLowerCase().replaceAll(_whitespace, '');

  @override
  bool operator ==(Object other) {
    if (other is! ColumnMapping || other.columns.length != columns.length) return false;
    for (final e in columns.entries) {
      if (other.columns[e.key] != e.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAllUnordered(columns.entries.map((e) => Object.hash(e.key, e.value)));

  @override
  String toString() => 'ColumnMapping($columns)';
}

enum ImportIssueType {
  invalidDate,
  invalidAmount,

  /// 한 행에 출금과 입금이 모두 적혀 있다.
  bothWithdrawalAndDeposit,
  unknownKind,
  missingAccount,
  invalidCurrency,
  currencyMismatch,
  missingCounterAccount,
  sameAccountTransfer,
  missingIncomingAmount,

  /// 경고: 같은 거래가 이미 있다.
  duplicate,

  /// 경고: 없는 계좌라 새로 만든다.
  newAccount,
}

/// 행 검증 결과. Swift `ImportIssue`(연관값 있는 enum) 이식.
class ImportIssue {
  const ImportIssue._(this.type, {this.text = '', this.accountCurrency, this.cellCurrency});

  const ImportIssue.invalidDate(String text) : this._(ImportIssueType.invalidDate, text: text);
  const ImportIssue.invalidAmount(String text) : this._(ImportIssueType.invalidAmount, text: text);
  const ImportIssue.unknownKind(String text) : this._(ImportIssueType.unknownKind, text: text);
  const ImportIssue.invalidCurrency(String text) : this._(ImportIssueType.invalidCurrency, text: text);
  const ImportIssue.currencyMismatch({
    required String account,
    required CurrencyCode accountCurrency,
    required CurrencyCode cell,
  }) : this._(ImportIssueType.currencyMismatch, text: account, accountCurrency: accountCurrency, cellCurrency: cell);
  const ImportIssue.newAccount(String name) : this._(ImportIssueType.newAccount, text: name);

  static const bothWithdrawalAndDeposit = ImportIssue._(ImportIssueType.bothWithdrawalAndDeposit);
  static const missingAccount = ImportIssue._(ImportIssueType.missingAccount);
  static const missingCounterAccount = ImportIssue._(ImportIssueType.missingCounterAccount);
  static const sameAccountTransfer = ImportIssue._(ImportIssueType.sameAccountTransfer);
  static const missingIncomingAmount = ImportIssue._(ImportIssueType.missingIncomingAmount);
  static const duplicate = ImportIssue._(ImportIssueType.duplicate);

  final ImportIssueType type;

  /// 읽지 못한 셀 값, 또는 계좌 이름(currencyMismatch·newAccount).
  final String text;
  final CurrencyCode? accountCurrency;
  final CurrencyCode? cellCurrency;

  bool get isBlocking => switch (type) {
        ImportIssueType.duplicate || ImportIssueType.newAccount => false,
        _ => true,
      };

  String get message {
    final shown = text.isEmpty ? '(빈칸)' : text;
    return switch (type) {
      ImportIssueType.invalidDate => '날짜를 읽을 수 없습니다: $shown',
      ImportIssueType.invalidAmount => '금액을 읽을 수 없습니다: $shown',
      ImportIssueType.bothWithdrawalAndDeposit => '출금과 입금이 한 행에 모두 있습니다',
      ImportIssueType.unknownKind => '구분은 수입·지출·이체 중 하나여야 합니다: $text',
      ImportIssueType.missingAccount => '계좌가 비어 있습니다',
      ImportIssueType.invalidCurrency => '통화 코드를 읽을 수 없습니다: $text',
      ImportIssueType.currencyMismatch => "'$text' 계좌는 $accountCurrency 계좌인데 통화가 $cellCurrency로 적혀 있습니다",
      ImportIssueType.missingCounterAccount => '이체는 상대 계좌가 필요합니다',
      ImportIssueType.sameAccountTransfer => '같은 계좌로는 이체할 수 없습니다',
      ImportIssueType.missingIncomingAmount => '통화가 다른 계좌로 이체할 때는 입금액이 필요합니다',
      ImportIssueType.duplicate => '이미 같은 거래가 있습니다',
      ImportIssueType.newAccount => "'$text' 계좌를 새로 만듭니다",
    };
  }

  @override
  bool operator ==(Object other) =>
      other is ImportIssue &&
      other.type == type &&
      other.text == text &&
      other.accountCurrency == accountCurrency &&
      other.cellCurrency == cellCurrency;

  @override
  int get hashCode => Object.hash(type, text, accountCurrency, cellCurrency);

  @override
  String toString() => 'ImportIssue.${type.name}($text)';
}

class ImportedRow {
  ImportedRow({
    required this.id,
    this.day,
    this.kind,
    this.amount,
    this.currency,
    required this.account,
    this.counterAccount,
    this.incomingAmount,
    this.category = '',
    this.subcategory = '',
    this.content = '',
    this.memo = '',
    List<String>? tags,
    List<ImportIssue>? issues,
  })  : tags = tags ?? [],
        issues = issues ?? [];

  /// 파일에서의 행 번호(1부터, 엑셀과 같게).
  final int id;
  LocalDay? day;
  TransactionKind? kind;
  Decimal? amount;
  CurrencyCode? currency;
  String account;
  String? counterAccount;
  Decimal? incomingAmount;
  String category;
  String subcategory;
  String content;
  String memo;
  List<String> tags;
  List<ImportIssue> issues;

  bool get hasBlockingIssue => issues.any((i) => i.isBlocking);
  bool get isDuplicate => issues.contains(ImportIssue.duplicate);

  String? get fingerprint {
    final day = this.day, kind = this.kind, amount = this.amount, currency = this.currency;
    if (day == null || kind == null || amount == null || currency == null) return null;
    return ImportFingerprint.make(
        day: day, kind: kind, amount: amount, currency: currency, account: account, content: content);
  }
}

/// 중복 판별 키: 날짜·구분·금액·통화·계좌·내용이 모두 같으면 같은 거래로 본다.
abstract final class ImportFingerprint {
  static String make({
    required LocalDay day,
    required TransactionKind kind,
    required Decimal amount,
    required CurrencyCode currency,
    required String account,
    required String content,
  }) =>
      [
        day.iso,
        kind.name,
        DecimalText.encode(amount),
        currency.code,
        ImportContext.normalizeName(account),
        ImportContext.normalizeName(content),
      ].join('|');
}

/// "03/04/2024"처럼 연도가 뒤에 오는 날짜를 읽는 순서.
enum AmbiguousDateOrder { dayFirst, monthFirst }

class ImportContext {
  ImportContext({
    required this.baseCurrency,
    Map<String, CurrencyCode> accounts = const {},
    Set<String>? existingFingerprints,
    this.ambiguousDateOrder = AmbiguousDateOrder.dayFirst,
  })  : accounts = _normalizedAccounts(accounts),
        existingFingerprints = existingFingerprints ?? {};

  CurrencyCode baseCurrency;

  /// 이미 있는 계좌: 정규화한 이름 → 통화.
  Map<String, CurrencyCode> accounts;
  Set<String> existingFingerprints;

  /// "03/04/2024"처럼 연도가 뒤에 오는 날짜를 읽는 순서.
  AmbiguousDateOrder ambiguousDateOrder;

  ImportContext copy() => ImportContext(
        baseCurrency: baseCurrency,
        accounts: accounts,
        existingFingerprints: {...existingFingerprints},
        ambiguousDateOrder: ambiguousDateOrder,
      );

  static Map<String, CurrencyCode> _normalizedAccounts(Map<String, CurrencyCode> accounts) {
    final result = <String, CurrencyCode>{};
    accounts.forEach((name, currency) => result.putIfAbsent(normalizeName(name), () => currency));
    return result;
  }

  static final _whitespaceRun = RegExp(r'\s+', unicode: true);

  static String normalizeName(String name) {
    final trimmed = name.trim().toLowerCase();
    if (trimmed.isEmpty) return '';
    return trimmed.split(_whitespaceRun).join(' ');
  }
}

class NewAccount {
  const NewAccount({required this.name, required this.currency});

  final String name;
  final CurrencyCode currency;

  @override
  bool operator ==(Object other) => other is NewAccount && other.name == name && other.currency == currency;

  @override
  int get hashCode => Object.hash(name, currency);

  @override
  String toString() => 'NewAccount($name, $currency)';
}

class ImportPreview {
  const ImportPreview({required this.mapping, required this.rows, required this.newAccounts});

  final ColumnMapping mapping;
  final List<ImportedRow> rows;
  final List<NewAccount> newAccounts;

  List<ImportedRow> get importable => rows.where((r) => !r.hasBlockingIssue).toList();
  int get errorCount => rows.where((r) => r.hasBlockingIssue).length;
  int get duplicateCount => rows.where((r) => r.isDuplicate && !r.hasBlockingIssue).length;
}

/// 표(CSV·XLSX에서 읽은 문자열 2차원 배열)를 거래 후보로 바꾸고 검증한다.
/// 저장은 하지 않는다. 미리보기에서 사용자가 확인한 뒤 앱이 저장한다.
abstract final class ImportParser {
  /// 머리글 행 찾기. 은행·카드사 내역은 위에 제목·조회 기간 같은 줄이 있는 경우가 많다.
  /// 앞쪽 maxScan행 중 알아본 항목이 가장 많은 행(필수 항목은 가중치 2배). 하나도 없으면 0.
  static int detectHeaderRow(List<List<String>> table, {int maxScan = 20}) {
    var bestRow = 0, bestScore = 0;
    for (var index = 0; index < table.length && index < maxScan; index++) {
      final mapping = ColumnMapping.detect(table[index]);
      final score = mapping.columns.keys
          .fold<int>(0, (sum, f) => sum + (ColumnMapping.requiredFields.contains(f) ? 2 : 1));
      if (score > bestScore) {
        bestRow = index;
        bestScore = score;
      }
    }
    return bestRow;
  }

  static ImportPreview preview({
    required List<List<String>> table,
    int headerRow = 0,
    ColumnMapping? mapping,
    required ImportContext context,
  }) {
    if (headerRow < 0 || headerRow >= table.length) {
      return ImportPreview(mapping: mapping ?? ColumnMapping(), rows: const [], newAccounts: const []);
    }
    final resolved = mapping ?? ColumnMapping.detect(table[headerRow]);
    final newAccounts = <String, NewAccount>{};
    final order = <String>[];
    final rows = <ImportedRow>[];

    for (var index = headerRow + 1; index < table.length; index++) {
      final cells = table[index];
      if (!cells.any((c) => _trimWhitespaces(c).isNotEmpty)) continue;
      rows.add(_parseRow(cells, index + 1, resolved, context, newAccounts, order));
    }
    return ImportPreview(
      mapping: resolved,
      rows: rows,
      newAccounts: [for (final key in order) ?newAccounts[key]],
    );
  }

  static ImportedRow _parseRow(
    List<String> cells,
    int rowNumber,
    ColumnMapping mapping,
    ImportContext context,
    Map<String, NewAccount> newAccounts,
    List<String> order,
  ) {
    String cell(ImportField field) {
      final i = mapping.columns[field];
      if (i == null || i < 0 || i >= cells.length) return '';
      return cells[i].trim();
    }

    final issues = <ImportIssue>[];

    final dateText = cell(ImportField.date);
    final day = DateCellParser.parse(dateText, order: context.ambiguousDateOrder);
    if (day == null) issues.add(ImportIssue.invalidDate(dateText));

    // 금액은 부호 있는 값으로 읽는다(음수 = 출금). 출금·입금 열이면 출금은 음수, 입금은 양수로 바꾼다.
    Decimal? amount;
    if (mapping.usesSplitAmount) {
      final withdrawalText = cell(ImportField.withdrawal);
      final depositText = cell(ImportField.deposit);
      Decimal? nonZeroAbs(String text) {
        final v = DecimalText.parseAmount(text);
        return v == null || v == Decimal.zero ? null : v.abs();
      }

      final withdrawal = nonZeroAbs(withdrawalText);
      final deposit = nonZeroAbs(depositText);
      if (withdrawal != null && deposit == null) {
        amount = -withdrawal;
      } else if (withdrawal == null && deposit != null) {
        amount = deposit;
      } else if (withdrawal != null && deposit != null) {
        issues.add(ImportIssue.bothWithdrawalAndDeposit);
      } else {
        final unreadable = [withdrawalText, depositText]
            .where((t) => t.isNotEmpty && DecimalText.parseAmount(t) == null)
            .firstOrNull;
        issues.add(ImportIssue.invalidAmount(unreadable ?? ''));
      }
    } else {
      final amountText = cell(ImportField.amount);
      amount = DecimalText.parseAmount(amountText);
      if (amount == null || amount == Decimal.zero) issues.add(ImportIssue.invalidAmount(amountText));
    }

    final kindText = cell(ImportField.kind);
    TransactionKind? kind;
    if (kindText.isEmpty) {
      // 구분이 없으면 부호로 판단한다(은행 내역: 음수 = 출금).
      if (amount != null && amount != Decimal.zero) {
        kind = amount < Decimal.zero ? TransactionKind.expense : TransactionKind.income;
      }
    } else {
      final parsed = TransactionKind.fromCell(kindText);
      if (parsed != null) {
        kind = parsed;
      } else {
        issues.add(ImportIssue.unknownKind(kindText));
      }
    }
    if (amount != null) amount = amount.abs();

    CurrencyCode? cellCurrency;
    final currencyText = cell(ImportField.currency);
    if (currencyText.isNotEmpty) {
      cellCurrency = CurrencyCode.tryParse(currencyText);
      if (cellCurrency == null) issues.add(ImportIssue.invalidCurrency(currencyText));
    }

    final account = cell(ImportField.account);
    CurrencyCode? currency;
    if (account.isEmpty) {
      issues.add(ImportIssue.missingAccount);
    } else {
      currency = _resolveAccount(account, cellCurrency, null, context, newAccounts, order, issues);
    }

    String? counterAccount;
    Decimal? incomingAmount;
    // 편한가계부 등 일부 앱은 이체를 '이체지출'로 적고 받는 계좌를 분류 칸에 둔다.
    final transferInCategory = kind == TransactionKind.transfer &&
        cell(ImportField.counterAccount).isEmpty &&
        const {'이체지출', '이체출금'}.contains(kindText.trim());
    if (kind == TransactionKind.transfer) {
      final counter = transferInCategory ? cell(ImportField.category) : cell(ImportField.counterAccount);
      if (counter.isEmpty) {
        issues.add(ImportIssue.missingCounterAccount);
      } else if (ImportContext.normalizeName(counter) == ImportContext.normalizeName(account)) {
        issues.add(ImportIssue.sameAccountTransfer);
      } else {
        counterAccount = counter;
        // 새 상대 계좌의 통화는 알 수 없으므로 출금 계좌 통화로 둔다.
        final counterCurrency = _resolveAccount(counter, null, currency, context, newAccounts, order, issues);
        if (currency != null && currency != counterCurrency) {
          incomingAmount = DecimalText.parseAmount(cell(ImportField.incomingAmount))?.abs();
          if (incomingAmount == null || incomingAmount == Decimal.zero) {
            issues.add(ImportIssue.missingIncomingAmount);
          }
        }
      }
    }

    final isTransfer = kind == TransactionKind.transfer;
    final row = ImportedRow(
      id: rowNumber,
      day: day,
      kind: kind,
      amount: amount,
      currency: currency,
      account: account,
      counterAccount: counterAccount,
      incomingAmount: incomingAmount,
      category: isTransfer ? '' : cell(ImportField.category),
      subcategory: isTransfer ? '' : cell(ImportField.subcategory),
      content: cell(ImportField.content),
      memo: cell(ImportField.memo),
      tags: cell(ImportField.tags).split(RegExp('[,# ]')).where((t) => t.isNotEmpty).toList(),
      issues: issues,
    );
    final fingerprint = row.fingerprint;
    if (fingerprint != null && context.existingFingerprints.contains(fingerprint)) {
      row.issues.add(ImportIssue.duplicate);
    }
    return row;
  }

  /// 계좌 통화를 정한다. 기존 계좌면 그 통화(엑셀 통화와 다르면 오류), 새 계좌면 엑셀 통화 → fallback → 기준 통화.
  static CurrencyCode _resolveAccount(
    String name,
    CurrencyCode? cellCurrency,
    CurrencyCode? fallback,
    ImportContext context,
    Map<String, NewAccount> newAccounts,
    List<String> order,
    List<ImportIssue> issues,
  ) {
    final key = ImportContext.normalizeName(name);
    final existing = context.accounts[key] ?? newAccounts[key]?.currency;
    if (existing != null) {
      if (cellCurrency != null && cellCurrency != existing) {
        issues.add(ImportIssue.currencyMismatch(account: name, accountCurrency: existing, cell: cellCurrency));
      }
      if (context.accounts[key] == null) issues.add(ImportIssue.newAccount(name));
      return existing;
    }
    final currency = cellCurrency ?? fallback ?? context.baseCurrency;
    newAccounts[key] = NewAccount(name: name, currency: currency);
    order.add(key);
    issues.add(ImportIssue.newAccount(name));
    return currency;
  }
}

/// Swift `CharacterSet.whitespaces`(공백 문자 + 탭, 줄바꿈 제외)로 앞뒤를 자른다.
String _trimWhitespaces(String text) =>
    text.replaceAll(RegExp(r'^[\p{Zs}\t]+|[\p{Zs}\t]+$', unicode: true), '');

/// 날짜 셀 해석.
abstract final class DateCellParser {
  static final _serial = RegExp(r'^\d{5}(\.\d+)?$');
  static final _digits = RegExp(r'\d+');

  /// 지원 형식: 2024-01-02, 2024/1/2, 2024.01.02, 20240102, 2024년 1월 2일, 시각이 붙은 형식,
  /// 엑셀 날짜 일련번호(45293), 02/01/2024(order에 따라 일/월 순서 결정).
  static LocalDay? parse(String text, {AmbiguousDateOrder order = AmbiguousDateOrder.dayFirst}) {
    final trimmed = _trimWhitespaces(text);
    if (trimmed.isEmpty) return null;

    // 엑셀 일련번호: 1899-12-30 기준 일수. 소수부는 시각이다.
    if (_serial.hasMatch(trimmed)) {
      final serial = double.tryParse(trimmed);
      if (serial != null) {
        final base = LocalDay.of(1899, 12, 30)!;
        return base.addingDays(serial.floor());
      }
    }

    // 시각 부분(공백 또는 'T' 뒤)은 버린다.
    final datePart = trimmed.split(RegExp('[ T]')).where((s) => s.isNotEmpty).firstOrNull ?? trimmed;
    final source = trimmed.contains('년') ? trimmed : datePart;
    final groups = _digits.allMatches(source).map((m) => m.group(0)!).toList();

    if (groups.length == 1 && groups[0].length == 8) {
      final n = int.tryParse(groups[0]);
      if (n != null) return LocalDay.of(n ~/ 10000, n ~/ 100 % 100, n % 100);
    }
    if (groups.length < 3) return null;
    final a = int.tryParse(groups[0]), b = int.tryParse(groups[1]), c = int.tryParse(groups[2]);
    if (a == null || b == null || c == null) return null;
    if (groups[0].length == 4) return LocalDay.of(a, b, c);
    if (groups[2].length == 4) {
      return order == AmbiguousDateOrder.dayFirst ? LocalDay.of(c, b, a) : LocalDay.of(c, a, b);
    }
    return null;
  }
}
