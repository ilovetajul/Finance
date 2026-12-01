import 'package:flutter_test/flutter_test.dart';
import 'package:financeflow/core/calculator_math.dart';

void main() {
  group('CalculatorMath', () {
    test('calculates supported arithmetic operations', () {
      expect(CalculatorMath.calculate(30, '+', 40), 70);
      expect(CalculatorMath.calculate(70, '-', 20), 50);
      expect(CalculatorMath.calculate(12, '×', 3), 36);
      expect(CalculatorMath.calculate(12, '÷', 3), 4);
    });

    test('rejects division by zero and non-finite results', () {
      expect(CalculatorMath.calculate(12, '÷', 0), isNull);
      expect(CalculatorMath.calculate(double.maxFinite, '×', 2), isNull);
    });

    test('converts a value to percentage', () {
      expect(CalculatorMath.percentage(250), 2.5);
      expect(CalculatorMath.percentage(0), 0);
    });
  });
}
