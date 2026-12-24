import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_lab3/data/alerts.dart';
import 'package:flutter_lab3/data/chat_api.dart';
import 'package:flutter_lab3/data/models.dart';
import 'package:flutter_lab3/main.dart';
import 'package:flutter_lab3/state/chat_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support.dart';

class Spy extends Alerts {
  final shows = <String>[];
  final cancellations = <String>[];
  bool allowed = true;

  @override
  Future<bool> enable() async => allowed;

  @override
  Future<void> show(String user, String id, String title, int count) async {
    shows.add('$user/$id/$count');
  }

  @override
  Future<void> cancel(String user, [String? id]) async {
    cancellations.add('$user/$id');
  }
}

class Server extends FakeApi {
  FailureKind? failure;
  @override
  Future<List<Channel>> channels(Session s) async {
    if (failure case final e?) throw ChatFailure(e);
    return [
      for (final c in await super.channels(s))
        Channel(c.id, c.name, c.description, rows[c.id]!.last.id)
    ];
  }

  void add(String id, [String author = 'bob']) {
    final list = rows[id]!;
    list.add(Message(
        id: list.last.id + 1,
        author: author,
        time: DateTime.now(),
        text: 'new ${list.length + 1}'));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Server api;
  late MemoryStore disk;
  late Spy alerts;
  ChatController app() => ChatController(api, disk, alerts: alerts);
  Future<ChatController> start() async {
    final m = app();
    await m.restore();
    await m.signIn('demo', 'lab3');
    return m;
  }

  Future<void> send(ChatController m, String id, String text) async {
    m.setDraft(id, text);
    await m.sendDraft(id);
  }

  setUp(() {
    api = Server();
    disk = MemoryStore();
    alerts = Spy();
  });

  test(
      'Кэш страниц и миниатюр доступен без сети, пустой канал не считался загруженным',
      () async {
    final m = await start();
    await m.refresh('a');
    await m.older('a');
    await settle();
    api.failure = api.readError = FailureKind.network;
    final next = app();
    await next.restore();
    await next.refresh('a');
    expect(next.channels, hasLength(2));
    expect(next.feed('a').messages, hasLength(40));
    expect(next.feed('a').error, FailureKind.network);
    expect(next.feed('b').initialized, isFalse);
    await next.picture('hills.png', full: false);
    expect(api.thumbs, 1);
    api.failure = api.readError = null;
    next.open(next.channels.first);
    await settle();
    await next.older('a');
    expect(next.feed('a').messages, hasLength(48));
    expect(next.feed('a').unread, 0);
  });

  test(
      'Пришло больше страницы, одно уведомление, нет дублей, свои и тихие исключены',
      () async {
    final m = await start();
    await m.toggleAlerts();
    m.open(m.channels.first);
    await settle();
    for (var i = 0; i < 42; i++) {
      api.add('b');
    }
    api.add('b', 'demo');
    api.add('a');
    await m.loadChannels();
    expect(alerts.shows, ['demo/b/42']);
    expect(m.feed('b').unread, 42);
    m.feed('a').scrollOffset = 200;
    m.markRead('a');
    expect(m.feed('a').unread, 1);
    m.feed('a').scrollOffset = 0;
    m.markRead('a');
    m.toggleMute('b');
    await settle();
    final next = app();
    await next.restore();
    expect(next.feed('a').unread, 0);
    expect(next.feed('b').unread, 42);
    api.add('b');
    await next.loadChannels();
    expect(next.feed('b').unread, 43);
    expect(alerts.shows, hasLength(1));
    await next.signOut();
    expect(alerts.cancellations, contains('demo/null'));
    expect(disk.users, isEmpty);
  });

  test('Отказ не отключает счётчик, параллельные обновления не дублируют GET',
      () async {
    final m = await start();
    alerts.allowed = false;
    expect(await m.toggleAlerts(), false);
    api.add('b');
    await Future.wait([m.loadChannels(), m.loadChannels()]);
    expect(api.feeds, 1);
    expect(m.feed('b').unread, 1);
    expect(alerts.shows, isEmpty);
  });

  test(
      'Очередь переживает перезапуск, правку, отмену и отправляется в порядке FIFO',
      () async {
    final m = await start();
    api.failure = FailureKind.network;
    for (final text in ['x', 'y', 'z']) {
      await send(m, 'a', text);
    }
    final items = m.feed('a').outgoing;
    m.updateQueued('a', items.last.key, 'first');
    await m.removeOutgoing('a', items[1].key);
    expect(api.posts, 0);
    api.failure = null;
    final next = app();
    await next.restore();
    await next.refresh('a');
    expect(next.feed('a').messages.take(2).map((m) => m.text), ['z', 'first']);
    expect(next.feed('a').outgoing, isEmpty);
    expect(api.posts, 2);
  });

  test('Закрытие во время POST блокирует только этот канал', () async {
    final m = await start();
    final gate = api.postGate = Completer<void>();
    final sending = send(m, 'a', 'pending');
    await settle();
    expect(api.posts, 1);
    await send(m, 'a', 'second');
    m.dispose();
    gate.complete();
    await sending;
    final next = app();
    await next.restore();
    final items = next.feed('a').outgoing;
    expect(items.last.status, Delivery.unconfirmed);
    expect(items.first.status, Delivery.queued);
    await send(next, 'b', 'independent');
    await next.loadChannels();
    expect(api.posts, 2);
    await next.removeOutgoing('a', items.last.key);
    expect(api.posts, 3);
    expect(api.rows['a']!.last.text, 'second');
    expect(api.rows['a']!.where((m) => m.text == 'pending'), hasLength(1));
  });

  test('401 на POST и переход из уведомления после входа только владельца',
      () async {
    final m = await start();
    api.postError = FailureKind.unauthorized;
    await send(m, 'a', 'private');
    expect(m.session, isNull);
    expect(m.channels, isEmpty);
    final next = app();
    next.tapped('demo', 'b');
    await next.restore();
    api.postError = null;
    await next.signIn('guest', 'lab3');
    expect(next.selected, isNull);
    expect(next.feed('a').outgoing, isEmpty);
    expect(api.posts, 1);
    await next.signOut();
    await next.signIn('demo', 'lab3');
    expect(next.selected?.id, 'b');
    expect(api.posts, 2);
    expect(api.rows['a']!.last.text, 'private');
  });

  test('Лимит кэша, повторная подгрузка вытесненной страницы', () async {
    final m = await start();
    for (var i = 0; i < 220; i++) {
      api.add('a');
    }
    await m.loadChannels();
    final next = app();
    await next.restore();
    expect(next.feed('a').messages, hasLength(ChannelFeed.limit));
    await next.older('a');
    expect(next.feed('a').messages, hasLength(ChannelFeed.limit + 20));
    expect(next.feed('a').unread, 220);
  });

  testWidgets(
      'Новые сообщения не сдвигают историю, переход в конец сбрасывает счётчик',
      (t) async {
    await start();
    final m = app();
    await t.pumpWidget(ChannelsApp(controller: m));
    await t.pumpAndSettle();
    await t.tap(find.text('Общий'));
    await t.pumpAndSettle();
    await t.drag(find.byKey(const ValueKey('history-a')), const Offset(0, 400));
    await t.pumpAndSettle();
    final before = m.feed('a').scrollOffset;
    expect(before, greaterThan(1));
    api.add('a');
    await m.loadChannels();
    await t.pumpAndSettle();
    expect(m.feed('a').scrollOffset, before);
    expect(m.feed('a').unread, 1);
    await t.tap(find.text('Новые сообщения'));
    await t.pumpAndSettle();
    expect(m.feed('a').unread, 0);
    expect(find.text('new 49'), findsOneWidget);
  });

  testWidgets(
      'Проверка через 30 секунд, пауза в фоне и немедленное обновление при возврате',
      (t) async {
    await start();
    final m = app();
    await t.pumpWidget(ChannelsApp(controller: m));
    await t.pumpAndSettle();
    final calls = api.channelCalls;
    api.add('a');
    await t.pump(const Duration(seconds: 30));
    await t.pumpAndSettle();
    expect(api.channelCalls, calls + 1);
    expect(m.feed('a').unread, 1);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    api.add('b');
    await t.pump(const Duration(seconds: 65));
    expect(api.channelCalls, calls + 1);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(api.channelCalls, calls + 2);
    expect(m.feed('b').unread, 1);
  });

  testWidgets('Правка и отмена без сети, повторная проверка из открытого чата',
      (t) async {
    await start();
    final m = app();
    api.failure = api.readError = FailureKind.network;
    await t.pumpWidget(ChannelsApp(controller: m));
    await t.pumpAndSettle();
    await t.tap(find.text('Общий'));
    await t.pumpAndSettle();
    expect(find.text('Этот чат ещё не загружен'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('draft')), 'one');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('send')));
    await t.pumpAndSettle();
    await t.tap(find.text('Изменить'));
    await t.pumpAndSettle();
    await t.enterText(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextFormField)),
        'two');
    await t.tap(find.text('Сохранить'));
    await t.pumpAndSettle();
    expect(find.text('two'), findsOneWidget);
    await t.tap(find.text('Отменить отправку'));
    await t.pumpAndSettle();
    expect(m.feed('a').outgoing, isEmpty);
    await send(m, 'a', 'three');
    api.failure = api.readError = null;
    await t.tap(find.byTooltip('Обновить').last);
    await t.pumpAndSettle();
    expect(api.posts, 1);
    expect(find.text('three'), findsOneWidget);
  });
}
