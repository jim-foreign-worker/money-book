import 'package:decimal/decimal.dart';

/// 예산 대비 사용 상태 단계.
enum BudgetLevel {
  ok,

  /// 80% 이상.
  near,

  /// 예산 초과.
  over,
}

/// 예산 대비 사용 상태. 예산이 없으면(null·0) 판정하지 않는다.
class BudgetCheck {
  const BudgetCheck({required this.budget, required this.spent});

  final Decimal budget;
  final Decimal spent;
  Decimal get remaining => budget - spent;
  double get ratio => budget > Decimal.zero ? (spent / budget).toDouble() : 0;

  BudgetLevel get level {
    if (spent > budget) return BudgetLevel.over;
    if (ratio >= nearThreshold) return BudgetLevel.near;
    return BudgetLevel.ok;
  }

  static const double nearThreshold = 0.8;

  /// 예산이 정해져 있을 때만 값이 있다.
  static BudgetCheck? make({required Decimal? budget, required Decimal spent}) {
    if (budget == null || budget <= Decimal.zero) return null;
    return BudgetCheck(budget: budget, spent: spent);
  }

  /// 새 지출을 더하면 예산을 처음으로 넘는지(이미 넘었으면 계속 넘는 중).
  /// 예산이 없으면 null → 경고하지 않는다.
  static BudgetCheck? afterAdding(Decimal amount, {required Decimal? budget, required Decimal spentBefore}) =>
      make(budget: budget, spent: spentBefore + amount);

  @override
  bool operator ==(Object other) => other is BudgetCheck && other.budget == budget && other.spent == spent;

  @override
  int get hashCode => Object.hash(budget, spent);
}
