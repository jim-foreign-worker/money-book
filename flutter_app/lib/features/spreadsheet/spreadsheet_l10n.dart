import 'package:material_ui/material_ui.dart';

import '../../core/records.dart';
import '../../core/spreadsheet/import_parser.dart';
import '../../l10n/tr.dart';

// 코어가 한국어로 돌려주는 문구를 화면 언어로 바꾼다. 키는 코어 문구 그대로(한국어 원문).

String fieldTitle(BuildContext context, ImportField field) => tr(context, field.title);

String kindTitle(BuildContext context, TransactionKind? kind) => kind == null ? '-' : tr(context, kind.title);

String issueMessage(BuildContext context, ImportIssue issue) {
  final shown = issue.text.isEmpty ? tr(context, '(빈칸)') : issue.text;
  return switch (issue.type) {
    ImportIssueType.invalidDate => tr(context, '날짜를 읽을 수 없습니다: %@', [shown]),
    ImportIssueType.invalidAmount => tr(context, '금액을 읽을 수 없습니다: %@', [shown]),
    ImportIssueType.bothWithdrawalAndDeposit => tr(context, '출금과 입금이 한 행에 모두 있습니다'),
    ImportIssueType.unknownKind => tr(context, '구분은 수입·지출·이체 중 하나여야 합니다: %@', [issue.text]),
    ImportIssueType.missingAccount => tr(context, '계좌가 비어 있습니다'),
    ImportIssueType.invalidCurrency => tr(context, '통화 코드를 읽을 수 없습니다: %@', [issue.text]),
    ImportIssueType.currencyMismatch =>
      tr(context, "'%@' 계좌는 %@ 계좌인데 통화가 %@로 적혀 있습니다", [issue.text, issue.accountCurrency, issue.cellCurrency]),
    ImportIssueType.missingCounterAccount => tr(context, '이체는 상대 계좌가 필요합니다'),
    ImportIssueType.sameAccountTransfer => tr(context, '같은 계좌로는 이체할 수 없습니다'),
    ImportIssueType.missingIncomingAmount => tr(context, '통화가 다른 계좌로 이체할 때는 입금액이 필요합니다'),
    ImportIssueType.duplicate => tr(context, '이미 같은 거래가 있습니다'),
    ImportIssueType.newAccount => tr(context, "'%@' 계좌를 새로 만듭니다", [issue.text]),
  };
}

/// 오류 대화상자(제목 + 메시지 + 확인). Swift `.alert(...) { Button("확인") }` 대응.
Future<void> showErrorDialog(BuildContext context, String title, String message) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr(c, '확인')))],
      ),
    );

/// 넓은 화면에서는 내용 폭을 줄여 가운데 둔다(휴대폰은 그대로).
Widget constrainedBody(Widget child, {double maxWidth = 820}) =>
    Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child));
