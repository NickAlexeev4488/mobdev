import 'package:flutter/material.dart';
import 'package:flutter_lab3/data/chat_api.dart';
import 'package:flutter_lab3/main.dart';
import 'package:flutter_lab3/state/chat_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  testWidgets(
      'Портрет → альбом → картинка → назад: не теряем черновик, не повторяем GET',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 840);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final api = FakeApi(),
        store = MemoryStore(),
        m = ChatController(api, store);
    await t.pumpWidget(ChannelsApp(controller: m));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('login')), 'demo');
    await t.enterText(find.byKey(const ValueKey('password')), 'bad');
    await t.tap(find.text('Войти'));
    await t.pumpAndSettle();
    expect(find.text('Неверный логин или пароль'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('password')), 'lab3');
    await t.tap(find.text('Войти'));
    await t.pumpAndSettle();
    await t.tap(find.text('Общий'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('draft')), 'Черновик');
    await t.pumpAndSettle();
    final count = api.count;
    t.view.physicalSize = const Size(840, 390);
    await t.pumpAndSettle();
    expect(find.text('Фото'), findsOneWidget);
    expect(find.text('Черновик'), findsWidgets);
    expect(api.count, count);
    await t.tap(find.byKey(const ValueKey('thumb-hills.png')).first);
    await t.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    final openCount = api.count;
    t.view.physicalSize = const Size(390, 840);
    await t.pumpAndSettle();
    expect(api.count, openCount);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Общий'), findsOneWidget);
    expect(find.text('Черновик'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(m.selected, isNull);
    expect(m.session, isNotNull);
  });
  testWidgets('Ручной повтор требует предупреждения, отмена не делает POST',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 800);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final api = FakeApi(), store = MemoryStore();
    final m = await connected(api, store);
    final app = ChatController(api, store);
    await t.pumpWidget(ChannelsApp(controller: app));
    await t.pumpAndSettle();
    await t.tap(find.text('Общий'));
    await t.pumpAndSettle();
    api.postError = FailureKind.network;
    await t.enterText(find.byKey(const ValueKey('draft')), 'тест');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('send')));
    await t.pumpAndSettle();
    expect(find.text('Не удалось подтвердить отправку'), findsOneWidget);
    await t.tap(find.text('Повторить отправку'));
    await t.pumpAndSettle();
    expect(find.text('Отправить ещё раз?'), findsOneWidget);
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(api.posts, 1);
    api.postError = null;
    await t.tap(find.text('Повторить отправку'));
    await t.pumpAndSettle();
    await t.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Повторить отправку')));
    await t.pumpAndSettle();
    expect(api.posts, 2);
    expect(find.text('Отправлено'), findsOneWidget);
    expect(app.draft('a'), '');
    m.dispose();
  });
}
