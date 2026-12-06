// Swift BudgetCheckTests.swift 를 옮긴 것.
import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/ledger/budget_check.dart';

Decimal n(int v) => Decimal.fromInt(v);

void main() {
  test('noBudgetMeansNoCheck', () {
    expect(BudgetCheck.make(budget: null, spent: n(1000000)), isNull);
    expect(BudgetCheck.make(budget: Decimal.zero, spent: n(1000000)), isNull);
    expect(BudgetCheck.afterAdding(n(50000), budget: null, spentBefore: Decimal.zero), isNull);
  });

  test('levels', () {
    expect(BudgetCheck(budget: n(1000000), spent: n(500000)).level, BudgetLevel.ok);
    expect(BudgetCheck(budget: n(1000000), spent: n(800000)).level, BudgetLevel.near);
    expect(BudgetCheck(budget: n(1000000), spent: n(1000000)).level, BudgetLevel.near);
    expect(BudgetCheck(budget: n(1000000), spent: n(1000001)).level, BudgetLevel.over);
  });

  test('addingCrossesBudget', () {
    final check = BudgetCheck.afterAdding(n(60000), budget: n(1000000), spentBefore: n(950000));
    expect(check, isNotNull);
    expect(check!.level, BudgetLevel.over);
    expect(check.remaining, n(-10000));
  });
}
