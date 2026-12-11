import 'package:calculator/expression.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Приоритет, скобки и проценты', () {
    for (final item in {
      '12+5*3': 27,
      '(12+5)*3': 51,
      '20/4+7': 12,
      '12+5*3/2': 19.5,
      '15.5*2': 31,
      '200*(−5%)': -10
    }.entries) {
      expect(evaluate(item.key), item.value);
    }
  });
  test('Некорректный ввод', () {
    for (final text in ['', '1/0', '(1+2', '1)', '2+−1', '1.2.3', '2*']) {
      expect(() => evaluate(text), throwsFormatException);
    }
  });
}
