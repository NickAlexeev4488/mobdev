import 'package:flutter/material.dart';
import 'package:flutter_lab3/main.dart' as app;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Запускать с локальным mock. Использует настоящие HTTP и хранилища платформы.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android: вход → чат → отправка → обновление → выход',
      (tester) async {
    app.main();
    Future<void> waitFor(Finder f) async {
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      while (f.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 120));
      }
      expect(f, findsWidgets);
    }

    await tester.pumpAndSettle();
    final logout = find.byTooltip('Выйти из аккаунта');
    if (logout.evaluate().isNotEmpty) {
      await tester.tap(logout);
      await tester.pumpAndSettle();
    }
    final login = find.byKey(const ValueKey('login'));
    await waitFor(login);
    await tester.enterText(login, 'demo');
    await tester.enterText(find.byKey(const ValueKey('password')), 'lab3');
    await tester.tap(find.text('Войти'));
    await waitFor(find.text('Общий'));
    await tester.tap(find.text('Общий'));
    await waitFor(find.byKey(const ValueKey('draft')));
    final text = 'Проверка ${DateTime.now().millisecondsSinceEpoch}';
    await tester.enterText(find.byKey(const ValueKey('draft')), text);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send')));
    await waitFor(find.text('Отправлено'));
    await tester.tap(find.byTooltip('Обновить').last);
    await tester.pumpAndSettle();
    expect(find.text(text), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(logout);
    await waitFor(login);
  });
}
