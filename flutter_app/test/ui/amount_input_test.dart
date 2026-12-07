import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/ui/amount_input.dart';

/// 금액 칸의 천 단위 기호: 앱 언어를 따른다(통화가 아니라). 한국어는 VND 도 70,000.
void main() {
  final ko = AmountSeparators.forLocale('ko');
  final vi = AmountSeparators.forLocale('vi');

  test('언어별 기호', () {
    expect((ko.group, ko.decimal), (',', '.'));
    expect((vi.group, vi.decimal), ('.', ','));
    expect(ko.format(Decimal.parse('1234567.5')), '1,234,567.5');
    expect(vi.format(Decimal.parse('1234567.5')), '1.234.567,5');
    expect(ko.format(Decimal.parse('-70000')), '-70,000');
    expect(vi.format(Decimal.parse('999')), '999');
  });

  test('읽기: 그 언어의 기호 뜻대로', () {
    expect(vi.parse('70.000'), Decimal.parse('70000'));
    expect(vi.parse('1.234,5'), Decimal.parse('1234.5'));
    expect(ko.parse('70,000'), Decimal.parse('70000'));
    expect(ko.parse('1,234.5'), Decimal.parse('1234.5'));
    expect(ko.parse('-1,000'), Decimal.parse('-1000'));
    expect(ko.parse(''), isNull);
    expect(ko.normalize('1,234.50'), '1234.50');
  });

  TextEditingValue type(AmountInputFormatter f, String before, String after) => f.formatEditUpdate(
      TextEditingValue(text: before, selection: TextSelection.collapsed(offset: before.length)),
      TextEditingValue(text: after, selection: TextSelection.collapsed(offset: after.length)));

  test('치는 대로 천 단위 기호를 넣는다', () {
    final f = AmountInputFormatter(vi);
    expect(type(f, '7.000', '7.0000').text, '70.000');
    expect(type(AmountInputFormatter(ko), '7,000', '7,0000').text, '70,000');
    expect(type(f, '70.000', '70.0000').selection.baseOffset, '700.000'.length);
  });

  test('방금 친 . 이나 , 는 소수점(키패드가 앱 언어와 달라도)', () {
    final f = AmountInputFormatter(vi);
    expect(type(f, '12', '12.').text, '12,');
    expect(type(f, '12,', '12,5').text, '12,5');
    expect(type(AmountInputFormatter(ko), '12', '12,').text, '12.');
    // 소수점은 하나만.
    expect(type(AmountInputFormatter(ko), '1.5', '1.5.').text, '1.5');
    expect(type(AmountInputFormatter(ko), '', '.').text, '0.');
  });

  test('붙여 넣은 글자는 그 언어의 기호 뜻대로', () {
    final f = AmountInputFormatter(vi);
    expect(type(f, '', '70.000').text, '70.000');
    expect(type(AmountInputFormatter(ko), '', '1,234,567').text, '1,234,567');
  });

  test('음수는 허용한 칸에서만', () {
    expect(type(AmountInputFormatter(ko, allowNegative: true), '', '-').text, '-');
    expect(type(AmountInputFormatter(ko, allowNegative: true), '-100', '-1000').text, '-1,000');
    expect(type(AmountInputFormatter(ko), '', '-5').text, '5');
  });
}
