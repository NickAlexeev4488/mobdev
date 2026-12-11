import 'package:calculator/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> press(WidgetTester tester, String key) async {
  final button = find.widgetWithText(OutlinedButton, key);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('В каждом числе допускается одна точка', (tester) async {
    app.main();
    await tester.pumpAndSettle();
    for (final key in ['1', '.', '.', '2', '.', '+', '3', '.', '.', '4']) {
      await press(tester, key);
    }
    expect(find.text('1.2+3.4'), findsOneWidget);
    await press(tester, '=');
    expect(find.text('Последний результат: 4.6'), findsOneWidget);
  });

  testWidgets('Следующий оператор игнорируется после оператора',
      (tester) async {
    app.main();
    await tester.pumpAndSettle();
    for (final key in ['2', '+', '=']) {
      await press(tester, key);
    }
    const message = 'Ожидается число или открывающая скобка';
    expect(find.text(message), findsOneWidget);
    for (final key in ['+', '−', '*', '/']) {
      await press(tester, key);
      expect(find.text('2+'), findsOneWidget);
      expect(find.text(message), findsOneWidget);
    }
    for (final (digit, operator, rejected, expression) in [
      ('3', '*', '/', '2+3*'),
      ('4', '/', '*', '2+3*4/'),
    ]) {
      await press(tester, digit);
      await press(tester, operator);
      await press(tester, rejected);
      expect(find.text(expression), findsOneWidget);
    }
    await press(tester, '2');
    await press(tester, '=');
    expect(find.text('Последний результат: 8'), findsOneWidget);
  });

  testWidgets('Ведущий ноль заменяется в текущем числе', (tester) async {
    app.main();
    await tester.pumpAndSettle();
    for (final (keys, expression) in [
      (['0', '0'], '0'),
      (['7'], '7'),
      (['+', '0', '0', '3'], '7+3'),
      (['*', '(', '0', '4'], '7+3*(4'),
      (['+', '0', '.', '0', '5'], '7+3*(4+0.05'),
      (['*', '1', '0', '5'], '7+3*(4+0.05*105'),
    ]) {
      for (final key in keys) {
        await press(tester, key);
      }
      expect(
          find.text(expression), findsNWidgets(expression.length == 1 ? 2 : 1));
    }
  });

  testWidgets('История переходит направо и сохраняется при повороте',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    app.main();
    await tester.pumpAndSettle();
    await press(tester, '7');
    await press(tester, '=');
    await press(tester, '+');

    final input = find.text('7+');
    final title = find.text('История');
    final entry = find.text('7 = 7');
    expect(
        tester.getTopLeft(title).dy, greaterThan(tester.getTopLeft(input).dy));
    tester.view.physicalSize = const Size(568, 320);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 24, right: 24);
    addTearDown(tester.view.resetPadding);
    await tester.pumpAndSettle();
    expect(
        tester.getTopLeft(title).dx, greaterThan(tester.getTopRight(input).dx));
    expect(find.byType(OutlinedButton).hitTestable(), findsNWidgets(26));
    final zero = find.widgetWithText(OutlinedButton, '0');
    final sign = find.widgetWithText(OutlinedButton, '±');
    final equals = find.widgetWithText(OutlinedButton, '=');
    expect(tester.getCenter(zero).dy, tester.getCenter(sign).dy);
    expect(tester.getCenter(zero).dx, greaterThan(tester.getCenter(sign).dx));
    expect(tester.getBottomRight(equals).dy, closeTo(288, 1));
    await tester.tap(zero);
    await tester.pumpAndSettle();
    expect(find.text('7+0'), findsOneWidget);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('7'), findsNWidgets(2));

    tester.view.physicalSize = const Size(900, 500);
    await tester.pumpAndSettle();
    expect(tester.getBottomRight(equals).dy, closeTo(468, 1));

    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpAndSettle();
    expect(entry, findsOneWidget);
    expect(tester.getTopLeft(title).dx,
        tester.getTopLeft(find.text('Последний результат: 7')).dx);
  });

  testWidgets('Память, восстановление ошибки и история', (tester) async {
    app.main();
    await tester.pumpAndSettle();

    for (final key in ['3', 'M−', 'MR', '=', '/', '0', '=']) {
      await press(tester, key);
    }
    await tester.restartAndRestore();
    expect(find.text('Деление на ноль'), findsOneWidget);
    expect(find.text('Память: −3'), findsOneWidget);
    final entry = find.text('(−3) = −3');
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('(−3)'), findsOneWidget);
    expect(find.text('Последний результат: −3'), findsOneWidget);
  });
}
