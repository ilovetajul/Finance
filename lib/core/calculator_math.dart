/// Pure calculator operations used by the Add Transaction calculator.
class CalculatorMath {
  CalculatorMath._();

  /// Returns null for division by zero or any non-finite result.
  static double? calculate(double a, String operator, double b) {
    final result = switch (operator) {
      '+' => a + b,
      '-' => a - b,
      '×' => a * b,
      '÷' => b == 0 ? double.nan : a / b,
      _ => b,
    };
    return result.isFinite ? result : null;
  }

  static double? percentage(double value) {
    if (!value.isFinite) return null;
    final result = value / 100;
    return result.isFinite ? result : null;
  }
}
