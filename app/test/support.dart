import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_lab3/data/chat_api.dart';
import 'package:flutter_lab3/data/local_store.dart';
import 'package:flutter_lab3/data/models.dart';
import 'package:flutter_lab3/state/chat_controller.dart';

class MemoryStore implements LocalStore {
  Session? saved;
  final users = <String, String>{};
  int cleared = 0;
  @override
  Future<Session?> readSession() async => saved;
  @override
  Future<void> saveSession(Session session) async {
    saved = session;
  }

  @override
  Future<void> clearSession() async {
    saved = null;
    cleared++;
  }

  @override
  Future<LocalData> readUser(String user) async => users.containsKey(user)
      ? LocalData.decode(users[user]!)
      : const LocalData();
  @override
  Future<void> saveUser(String user, LocalData snapshot) async {
    users[user] = snapshot.encode();
  }

  @override
  Future<void> clearUser(String user) async {
    users.remove(user);
  }
}

class FakeApi implements ChatApi {
  static const list = [
    Channel('a', 'Общий', 'Первый канал'),
    Channel('b', 'Фото', 'Второй канал')
  ];
  final rows = <String, List<Message>>{};
  FakeApi() {
    for (final c in list) {
      rows[c.id] = List.generate(
          48,
          (i) => Message(
              id: i + 1,
              author: 'Автор',
              time: DateTime.utc(2025, 1, 1, 10, i),
              text: '${c.id}:${i + 1}',
              image: i == 47 ? 'hills.png' : null));
    }
  }
  int logins = 0, feeds = 0, thumbs = 0, fulls = 0, posts = 0, channelCalls = 0;
  int get count => logins + feeds + thumbs + fulls + posts + channelCalls;
  FailureKind? postError, readError;
  final readGates = <String, Completer<void>>{};
  Completer<void>? postGate, loginGate, channelsGate;
  @override
  Future<Session> login(String user, String password) async {
    logins++;
    await loginGate?.future;
    if (password != 'lab3') throw const ChatFailure(FailureKind.credentials);
    return Session(user, 'test-session');
  }

  @override
  Future<List<Channel>> channels(Session s) async {
    channelCalls++;
    await channelsGate?.future;
    return list;
  }

  @override
  Future<MessagePage> history(Session s, String c,
      {int? before, int? after}) async {
    feeds++;
    await readGates[c]?.future;
    if (readError case final e?) throw ChatFailure(e);
    final sorted = rows[c]!
        .where((m) =>
            (before == null || m.id < before) &&
            (after == null || m.id > after))
        .toList()
      ..sort((a, b) =>
          after == null ? b.id.compareTo(a.id) : a.id.compareTo(b.id));
    final page = sorted.take(20).toList();
    return MessagePage(
        page, after == null && sorted.length > 20 ? page.last.id : null);
  }

  @override
  Future<Message> send(Session s, String c, String text) async {
    posts++;
    await postGate?.future;
    if (postError case final e?) throw ChatFailure(e);
    final m = Message(
        id: rows[c]!.length + 1,
        author: s.user,
        time: DateTime.now(),
        text: text);
    rows[c]!.add(m);
    return m;
  }

  @override
  Future<Uint8List> picture(Session s, String name,
      {required bool full}) async {
    if (full) {
      fulls++;
    } else {
      thumbs++;
    }
    return base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGMIaC0BAAJyAUouqbJwAAAAAElFTkSuQmCC');
  }
}

Future<void> settle() => Future<void>.delayed(Duration.zero);
Future<ChatController> connected(FakeApi api, MemoryStore store) async {
  final m = ChatController(api, store);
  await m.restore();
  await m.signIn('demo', 'lab3');
  return m;
}
