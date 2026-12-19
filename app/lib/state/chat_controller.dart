import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/chat_api.dart';
import '../data/local_store.dart';
import '../data/models.dart';

class ChannelFeed {
  final Map<int, Message> _messages = {};
  final Map<String, Outgoing> _outgoing = {};
  final Set<int> _confirmed = {};
  bool initialized = false;
  bool loading = false;
  bool loadingOlder = false;
  int? before;
  int latestReadId = 0;
  FailureKind? error;
  FailureKind? olderError;
  double scrollOffset = 0;

  List<Message> get messages =>
      _messages.values.toList()..sort((a, b) => b.id.compareTo(a.id));
  List<Outgoing> get outgoing => _outgoing.values.toList().reversed.toList();
  bool get sending => _outgoing.values.any((e) => e.status == Delivery.sending);
  Delivery? status(int id) => _confirmed.contains(id) ? Delivery.sent : null;

  void _merge(Iterable<Message> messages) {
    for (final message in messages) {
      _messages[message.id] = message;
    }
  }
}

class ChatController extends ChangeNotifier {
  ChatController(this.api, this.store);

  final ChatApi api;
  final LocalStore store;
  Session? session;
  bool restoring = true;
  bool signingIn = false;
  bool changingAccount = false;
  bool channelsLoading = false;
  bool channelsLoaded = false;
  FailureKind? loginError;
  FailureKind? channelsError;
  bool storageError = false;
  List<Channel> _channels = const [];
  Channel? selected;
  final Map<String, ChannelFeed> _feeds = {};
  final Map<String, String> _drafts = {};
  final Map<String, int> _revisions = {};
  final Map<(bool, String), Future<Uint8List>> _pictures = {};
  Future<void> _disk = Future.value();
  int _epoch = 0;
  int _serial = 0;
  bool _disposed = false;

  List<Channel> get channels => _channels;
  ChannelFeed feed(String channel) =>
      _feeds.putIfAbsent(channel, ChannelFeed.new);
  String draft(String channel) => _drafts[channel] ?? '';

  // Каждая сессия получает поколение. Поздние ответы не могут воскресить старый экран.
  bool _active(int epoch) => !_disposed && _epoch == epoch;
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  FailureKind _kind(Object problem) =>
      problem is ChatFailure ? problem.kind : FailureKind.server;

  Future<void> _write(Future<void> Function() action, int epoch) {
    _disk = _disk.then((_) async {
      try {
        await action();
      } catch (_) {
        if (_active(epoch)) {
          storageError = true;
          _changed();
        }
      }
    });
    return _disk;
  }

  Future<void> _persist() {
    final account = session;
    if (account == null) return Future.value();
    final snapshot = LocalData(
      drafts: Map.of(_drafts),
      revisions: Map.of(_revisions),
      outbox: _feeds
          .map((key, feed) => MapEntry(key, feed.outgoing.reversed.toList())),
    );
    // Снимки пишутся по порядку, включая запись пустого черновика и очистку.
    return _write(() => store.saveUser(account.user, snapshot), _epoch);
  }

  Future<void> _restoreUser(Session account) async {
    try {
      final local = await store.readUser(account.user);
      _drafts.addAll(local.drafts);
      _revisions.addAll(local.revisions);
      for (final entry in local.outbox.entries) {
        feed(entry.key)._outgoing.addEntries(
              entry.value.map((message) => MapEntry(message.key, message)),
            );
      }
    } catch (_) {
      storageError = true;
    }
  }

  Future<void> restore() async {
    try {
      final account = await store.readSession();
      if (_disposed) return;
      if (account != null) {
        await _restoreUser(account);
        if (_disposed) return;
        session = account;
      }
    } catch (_) {
      storageError = true;
    } finally {
      restoring = false;
      _changed();
    }
    if (!_disposed && session != null) await loadChannels();
  }

  Future<void> signIn(String user, String password) async {
    if (signingIn ||
        changingAccount ||
        session != null ||
        restoring ||
        user.trim().isEmpty ||
        password.isEmpty) {
      return;
    }
    final epoch = ++_epoch;
    signingIn = true;
    loginError = null;
    storageError = false;
    _changed();
    try {
      final account = await api.login(user.trim(), password);
      if (!_active(epoch)) return;
      await _write(() => store.saveSession(account), epoch);
      if (!_active(epoch)) return;
      await _restoreUser(account);
      if (!_active(epoch)) return;
      session = account;
    } catch (problem) {
      if (_active(epoch)) loginError = _kind(problem);
    } finally {
      if (_active(epoch)) {
        signingIn = false;
        _changed();
      }
    }
    if (_active(epoch) && session != null) await loadChannels();
  }

  Future<void> signOut({bool expired = false}) async {
    final account = session;
    if (account == null) return;
    final epoch = ++_epoch;
    session = null;
    selected = null;
    _channels = const [];
    channelsLoaded = channelsLoading = false;
    channelsError = null;
    loginError = expired ? FailureKind.unauthorized : null;
    _feeds.clear();
    _drafts.clear();
    _revisions.clear();
    _pictures.clear();
    storageError = false;
    changingAccount = true;
    _changed();
    // Новый вход ждёт удаления токена и всех локальных данных предыдущего пользователя.
    await _write(() async {
      try {
        await store.clearSession();
      } finally {
        await store.clearUser(account.user);
      }
    }, epoch);
    if (_active(epoch)) {
      changingAccount = false;
      _changed();
    }
  }

  bool _handleProtected(Object problem, int epoch) {
    if (!_active(epoch)) return false;
    if (_kind(problem) == FailureKind.unauthorized) {
      unawaited(signOut(expired: true));
      return false;
    }
    return true;
  }

  Future<void> loadChannels() async {
    final account = session;
    if (account == null || channelsLoading) return;
    final epoch = _epoch;
    channelsLoading = true;
    channelsError = null;
    _changed();
    try {
      final result = await api.channels(account);
      if (!_active(epoch)) return;
      _channels = List.unmodifiable(result);
      channelsLoaded = true;
    } catch (problem) {
      if (_handleProtected(problem, epoch)) channelsError = _kind(problem);
    } finally {
      if (_active(epoch)) {
        channelsLoading = false;
        _changed();
      }
    }
  }

  void open(Channel channel) {
    selected = channel;
    _changed();
    final state = feed(channel.id);
    if (!state.initialized && !state.loading) unawaited(refresh(channel.id));
  }

  void closeChat() {
    selected = null;
    _changed();
  }

  void setDraft(String channel, String value) {
    if (session == null || draft(channel) == value) return;
    if (value.isEmpty) {
      _drafts.remove(channel);
    } else {
      _drafts[channel] = value;
    }
    _revisions[channel] = (_revisions[channel] ?? 0) + 1;
    unawaited(_persist());
    _changed();
  }

  Future<void> refresh(String channel) async {
    final account = session;
    if (account == null) return;
    final state = feed(channel);
    if (state.loading || state.loadingOlder) return;
    final epoch = _epoch;
    state.loading = true;
    state.error = null;
    _changed();
    try {
      final first = !state.initialized || state._messages.isEmpty;
      if (first) {
        final page = await api.history(account, channel);
        if (!_active(epoch)) return;
        _absorb(state, page.messages);
        state.latestReadId =
            page.messages.fold(0, (a, m) => a > m.id ? a : m.id);
        state.before = page.before;
      } else {
        // Читаем новые записи от последнего виденного ID, не вытесняя старые.
        var after = state.latestReadId;
        while (true) {
          final page = await api.history(account, channel, after: after);
          if (!_active(epoch)) return;
          final next =
              page.messages.fold(after, (id, m) => m.id > id ? m.id : id);
          _absorb(state, page.messages);
          state.latestReadId = next;
          if (next == after || page.messages.length < HttpChatApi.pageSize) {
            break;
          }
          after = next;
        }
      }
      state.initialized = true;
    } catch (problem) {
      if (_handleProtected(problem, epoch)) state.error = _kind(problem);
    } finally {
      if (_active(epoch)) {
        state.loading = false;
        _changed();
      }
    }
  }

  // Превью загружаются при получении страницы, а не при смене ориентации.
  void _absorb(ChannelFeed state, List<Message> messages) {
    state._merge(messages);
    for (final m in messages) {
      if (m.image case final name?) {
        unawaited(picture(name, full: false)
            .then<void>((_) {}, onError: (Object _) {}));
      }
    }
  }

  Future<void> older(String channel) async {
    final account = session;
    if (account == null) return;
    final state = feed(channel);
    final before = state.before;
    if (before == null || state.loading || state.loadingOlder) return;
    final epoch = _epoch;
    state.loadingOlder = true;
    state.olderError = null;
    _changed();
    try {
      final page = await api.history(account, channel, before: before);
      if (!_active(epoch)) return;
      _absorb(state, page.messages);
      final next = page.before;
      state.before = next != null && next < before ? next : null;
    } catch (problem) {
      if (_handleProtected(problem, epoch)) state.olderError = _kind(problem);
    } finally {
      if (_active(epoch)) {
        state.loadingOlder = false;
        _changed();
      }
    }
  }

  Future<void> sendDraft(String channel) async {
    final text = draft(channel);
    if (session == null || text.trim().isEmpty) return;
    final state = feed(channel);
    if (state.sending) return;
    // Иначе неизменившийся неудачный черновик можно было бы отправить без предупреждения.
    if (hasUnconfirmedDraft(channel)) return;
    final item = Outgoing(
      '${DateTime.now().microsecondsSinceEpoch}-${_serial++}',
      text,
      _revisions[channel] ?? 0,
      Delivery.sending,
    );
    await _send(channel, state, item);
  }

  bool hasUnconfirmedDraft(String channel) => feed(channel).outgoing.any(
        (entry) =>
            entry.status == Delivery.unconfirmed &&
            entry.text.trim() == draft(channel).trim(),
      );

  Future<void> retrySend(String channel, String key) async {
    final state = feed(channel);
    final item = state._outgoing[key];
    if (session == null ||
        state.sending ||
        item?.status != Delivery.unconfirmed) {
      return;
    }
    await _send(channel, state, item!.withStatus(Delivery.sending));
  }

  Future<void> _send(String channel, ChannelFeed state, Outgoing item) async {
    final account = session;
    if (account == null) return;
    final epoch = _epoch;
    state._outgoing[item.key] = item;
    _changed();
    await _persist();
    if (!_active(epoch)) return;
    try {
      final message = await api.send(account, channel, item.text);
      if (!_active(epoch)) return;
      state._merge([message]);
      state._confirmed.add(message.id);
      state._outgoing.remove(item.key);
      // Сравниваем ревизию, а не только текст: новый набор может совпадать посимвольно.
      if ((_revisions[channel] ?? 0) == item.revision) {
        _drafts.remove(channel);
        _revisions[channel] = item.revision + 1;
      }
    } catch (problem) {
      if (!_handleProtected(problem, epoch)) return;
      state._outgoing[item.key] = item.withStatus(Delivery.unconfirmed);
    }
    if (_active(epoch)) {
      _changed();
      await _persist();
    }
  }

  void editOutgoing(String channel, String key) {
    final state = feed(channel);
    final item = state._outgoing[key];
    if (session == null ||
        item == null ||
        item.status != Delivery.unconfirmed) {
      return;
    }
    final old = draft(channel);
    // Оставляем пометку о неопределённой доставке, даже когда текст вернулся в поле.
    final text = old.trim().isEmpty
        ? item.text
        : (old == item.text || old.endsWith('\n${item.text}'))
            ? old
            : '$old\n${item.text}';
    if (old != text) setDraft(channel, text);
    if (text == item.text && item.revision != (_revisions[channel] ?? 0)) {
      state._outgoing[key] =
          Outgoing(key, text, _revisions[channel] ?? 0, item.status);
      unawaited(_persist());
      _changed();
    }
  }

  Future<Uint8List> picture(String name,
      {required bool full, bool retry = false}) {
    final account = session;
    if (account == null) {
      return Future.error(const ChatFailure(FailureKind.unauthorized));
    }
    final key = (full, name);
    if (retry) _pictures.remove(key);
    final epoch = _epoch;
    if (_pictures.length >= 96 && !_pictures.containsKey(key)) {
      _pictures.remove(_pictures.keys.first);
    }
    return _pictures.putIfAbsent(key, () async {
      try {
        return await api.picture(account, name, full: full);
      } catch (problem) {
        _handleProtected(problem, epoch);
        rethrow;
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
