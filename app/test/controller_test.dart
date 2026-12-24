import 'dart:async';

import 'package:flutter_lab3/data/chat_api.dart';
import 'package:flutter_lab3/data/models.dart';
import 'package:flutter_lab3/data/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_lab3/state/chat_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('9. Черновики alice и bob в одном канале хранятся отдельно', () async {
    SharedPreferences.setMockInitialValues({});
    final store = PlatformLocalStore();
    await store.saveUser('alice', const LocalData(drafts: {'lobby': 'А'}));
    expect((await store.readUser('bob')).drafts, isEmpty);
    await store.saveUser('bob', const LocalData(drafts: {'lobby': 'Б'}));
    expect((await store.readUser('alice')).drafts['lobby'], 'А');
    await store.clearUser('alice');
    expect((await store.readUser('alice')).drafts, isEmpty);
    expect((await store.readUser('bob')).drafts['lobby'], 'Б');
  });

  test('1. неверный пароль; повторный тап не отправляет второй запрос входа',
      () async {
    final api = FakeApi(),
        store = MemoryStore(),
        m = ChatController(api, store);
    await m.restore();
    await m.signIn('demo', 'bad');
    expect(m.loginError, FailureKind.credentials);
    api.loginGate = Completer();
    final login = m.signIn('demo', 'lab3');
    await m.signIn('demo', 'lab3');
    expect(api.logins, 2);
    expect(m.signingIn, isTrue);
    api.loginGate!.complete();
    await login;
    expect(m.channels, hasLength(2));
    expect(store.saved?.user, 'demo');
  });
  test(
      '2. три страницы, ошибка пагинации не стирает историю, новые записи без дублей',
      () async {
    final api = FakeApi(), m = await connected(api, MemoryStore());
    await m.refresh('a');
    expect(m.feed('a').messages, hasLength(20));
    api.readError = FailureKind.network;
    await m.older('a');
    expect(m.feed('a').messages, hasLength(20));
    api.readError = null;
    await m.older('a');
    await m.older('a');
    expect(m.feed('a').messages.map((x) => x.id).toSet(), hasLength(48));
    await m.refresh('a');
    expect(m.feed('a').messages, hasLength(48));
    expect(m.feed('a').before, isNull);
  });
  test(
      '4/9. автосохранение двух черновиков, перезапуск, удаление при смене аккаунта',
      () async {
    final api = FakeApi(),
        store = MemoryStore(),
        m = await connected(api, store);
    m.setDraft('a', 'Первый');
    m.setDraft('b', 'Второй');
    await settle();
    final restored = ChatController(api, store);
    await restored.restore();
    expect(restored.draft('a'), 'Первый');
    expect(restored.draft('b'), 'Второй');
    expect(api.logins, 1);
    await restored.signOut();
    expect(store.users, isEmpty);
    expect(store.saved, isNull);
    await restored.signIn('guest', 'lab3');
    expect(restored.draft('a'), '');
    expect(restored.draft('b'), '');
  });
  test(
      '5/6. неопределённый ответ, никакого автоматического POST; ручной повтор той же записи',
      () async {
    final api = FakeApi(),
        store = MemoryStore(),
        m = await connected(api, store);
    await m.refresh('a');
    m.setDraft('a', ' \n');
    await m.sendDraft('a');
    expect(api.posts, 0);
    m.setDraft('a', 'Сохранить меня');
    api.postError = FailureKind.network;
    await m.sendDraft('a');
    final key = m.feed('a').outgoing.single.key;
    expect(m.feed('a').outgoing.single.status, Delivery.unconfirmed);
    await m.sendDraft('a');
    await m.refresh('a');
    expect(api.posts, 1);
    final restored = ChatController(api, store);
    await restored.restore();
    expect(restored.feed('a').outgoing.single.key, key);
    expect(api.posts, 1);
    api.postError = null;
    api.postGate = Completer();
    final pending = restored.retrySend('a', key);
    await settle();
    expect(restored.feed('a').outgoing.single.key, key);
    await restored.retrySend('a', key);
    expect(api.posts, 2);
    api.postGate!.complete();
    await pending;
    expect(restored.draft('a'), '');
    expect(restored.feed('a').outgoing, isEmpty);
    await restored.refresh('a');
    expect(restored.feed('a').messages.where((x) => x.text == 'Сохранить меня'),
        hasLength(1));
    expect(restored.feed('a').status(49), Delivery.sent);
  });
  test(
      'Текст, введённый во время POST, не очищается; повторный тап подавляется',
      () async {
    final api = FakeApi(), m = await connected(api, MemoryStore());
    m.setDraft('a', 'первый');
    api.postGate = Completer();
    final sending = m.sendDraft('a');
    await settle();
    expect(m.feed('a').outgoing.single.status, Delivery.sending);
    await m.sendDraft('a');
    expect(api.posts, 1);
    m.setDraft('a', 'второй');
    api.postGate!.complete();
    await sending;
    expect(m.draft('a'), 'второй');
  });
  test(
      '7. ответ предыдущего канала и ответ после ручного выхода не меняют текущий экран',
      () async {
    final api = FakeApi(), m = await connected(api, MemoryStore());
    api.readGates['a'] = Completer();
    m.open(FakeApi.list[0]);
    m.open(FakeApi.list[1]);
    await settle();
    expect(m.selected!.id, 'b');
    expect(m.feed('b').messages.first.text, 'b:48');
    api.readGates['a']!.complete();
    await settle();
    expect(m.selected!.id, 'b');
    expect(m.feed('a').messages.first.text, 'a:48');
    api.readGates['b'] = Completer();
    final waiting = m.refresh('b');
    await m.signOut();
    api.readGates['b']!.complete();
    await waiting;
    expect(m.selected, isNull);
    expect(m.feed('b').messages, isEmpty);
  });
  test('Возврат в очищенный редактор не обходит подтверждение повтора',
      () async {
    final api = FakeApi(), m = await connected(api, MemoryStore());
    api.postError = FailureKind.network;
    m.setDraft('a', 'Сообщение');
    await m.sendDraft('a');
    final key = m.feed('a').outgoing.single.key;
    m.setDraft('a', '');
    m.editOutgoing('a', key);
    expect(m.draft('a'), 'Сообщение');
    await m.sendDraft('a');
    expect(api.posts, 1);
    api.postError = null;
    await m.retrySend('a', key);
    expect(m.draft('a'), isEmpty);
    expect(api.posts, 2);
  });

  test('8. параллельные 401 очищают сессию один раз', () async {
    final api = FakeApi(),
        store = MemoryStore(),
        m = await connected(api, store);
    api.readError = FailureKind.unauthorized;
    await Future.wait([m.refresh('a'), m.refresh('b')]);
    await settle();
    expect(store.cleared, 1);
    expect(m.loginError, FailureKind.unauthorized);
    expect(m.session, isNull);
  });
}
