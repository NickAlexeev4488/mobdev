import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/alerts.dart';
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
  int? cursor;
  int unread = 0;
  bool muted = false, draining = false;
  int? ceiling;
  static const limit = 200;

  Json snapshot() {
    final saved = messages.take(limit).toList();
    return {
      'messages': saved.map((m) => m.toJson()).toList(),
      'before': _messages.length > limit ? saved.last.id : before,
      'initialized': initialized,
      'cursor': cursor,
      'unread': unread,
      'muted': muted,
    };
  }

  void restore(Json data) {
    _merge((data['messages'] as List).map((m) => Message.fromJson(m as Json)));
    before = data['before'] as int?;
    initialized = data['initialized'] as bool;
    cursor = data['cursor'] as int?;
    unread = data['unread'] as int;
    muted = data['muted'] as bool;
  }

  void trim() {
    if (_messages.length <= limit) return;
    final oldest = messages[limit - 1].id;
    _messages.removeWhere((id, _) => id < oldest);
    _confirmed.removeWhere((id) => id < oldest);
    before = oldest;
    scrollOffset = 0;
    ceiling = null;
  }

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
  ChatController(this.api, this.store, {Alerts? alerts})
      : alerts = alerts ?? Alerts();

  final Alerts alerts;
  bool notifications = false, foreground = true;
  (String, String)? _target;
  final _thumbnails = <String, String>{};
  static const thumbLimit = 1024 * 1024;
  final _failedPictures = <(bool, String)>{};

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

  Future<bool> _write(Future<void> Function() action, int epoch) {
    final result = _disk.then((_) async {
      try {
        await action();
        return true;
      } catch (_) {
        if (_active(epoch)) {
          storageError = true;
          _changed();
        }
        return false;
      }
    });
    _disk = result.then((_) {});
    return result;
  }

  Future<bool> _persist() {
    final account = session;
    if (account == null) return Future.value(false);
    final snapshot = LocalData(
      channels: channelsLoaded ? _channels : null,
      feeds: _feeds.map((id, f) => MapEntry(id, f.snapshot())),
      thumbnails: Map.of(_thumbnails),
      notifications: notifications,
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
      _channels = local.channels ?? const [];
      channelsLoaded = local.channels != null;
      notifications = local.notifications;
      _thumbnails.addAll(local.thumbnails);
      local.feeds.forEach((id, data) => feed(id).restore(data));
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
    _failedPictures.clear();
    _thumbnails.clear();
    notifications = false;
    if (!expired && _target?.$1 == account.user) _target = null;
    storageError = false;
    changingAccount = true;
    _changed();
    await _write(() async {
      try {
        await store.clearSession();
      } finally {
        if (!expired) {
          await alerts.cancel(account.user);
          await store.clearUser(account.user);
        }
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

  Future<bool> toggleAlerts() async {
    final account = session;
    if (account == null) return false;
    final enabled = !notifications;
    if (enabled && !await alerts.enable()) return false;
    if (account != session) return false;
    notifications = enabled;
    _changed();
    if (!enabled) await alerts.cancel(account.user);
    await _persist();
    return true;
  }

  void toggleMute(String id) {
    final state = feed(id);
    state.muted = !state.muted;
    if (state.muted) unawaited(alerts.cancel(session!.user, id));
    unawaited(_persist());
    _changed();
  }

  void markRead(String id) {
    if (!foreground || selected?.id != id || session == null) return;
    final state = feed(id);
    if (state.scrollOffset > 1 || state.unread == 0) return;
    state.unread = 0;
    unawaited(alerts.cancel(session!.user, id));
    unawaited(_persist());
    _changed();
  }

  void tapped(String user, String id) {
    _target = (user, id);
    if (session?.user == user) unawaited(loadChannels());
  }

  Future<void> loadChannels() async {
    final account = session;
    if (account == null || channelsLoading) return;
    final epoch = _epoch;
    channelsLoading = true;
    _changed();
    try {
      final result = await api.channels(account);
      if (!_active(epoch)) return;
      _channels = List.unmodifiable(result);
      channelsLoaded = true;
      channelsError = null;
      for (final c in result) {
        feed(c.id).cursor ??= c.latestId;
      }
      for (final key in _failedPictures) {
        if (!key.$1) _pictures.remove(key);
      }
      _failedPictures.clear();
      await _persist();
      if (!_active(epoch)) return;
      _changed();
      await Future.wait([
        for (final c in result)
          if (c.id == selected?.id ||
              (c.latestId ?? 0) > (feed(c.id).cursor ?? 0))
            refresh(c.id),
        for (final c in result)
          if (feed(c.id)._outgoing.isNotEmpty) _drain(c.id),
      ]);
    } catch (problem) {
      if (_handleProtected(problem, epoch)) {
        channelsError = _kind(problem);
        if (selected != null) feed(selected!.id).error = channelsError;
      }
    } finally {
      if (_active(epoch)) {
        channelsLoading = false;
        if (_target?.$1 == account.user) {
          for (final c in _channels) {
            if (c.id == _target?.$2) {
              _target = null;
              open(c);
              break;
            }
          }
        }
        _changed();
      }
    }
  }

  void open(Channel channel) {
    if (selected != null && selected!.id != channel.id) {
      feed(selected!.id).trim();
    }
    selected = channel;
    _changed();
    unawaited(refresh(channel.id));
  }

  void closeChat() {
    if (selected != null) feed(selected!.id).trim();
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
    _changed();
    var incoming = 0;
    var needDelta = state.initialized;
    try {
      if (!state.initialized) {
        final page = await api.history(account, channel);
        if (!_active(epoch)) return;
        _absorb(state, page.messages);
        state.before = page.before;
        state.initialized = true;
        state.cursor ??= page.messages.firstOrNull?.id ?? 0;
        if (page.before == null || page.before! <= state.cursor!) {
          incoming = _advance(state, page.messages, account.user);
        } else {
          needDelta = true;
        }
      }
      if (needDelta) {
        while (true) {
          final after = state.cursor!;
          final page = await api.history(account, channel, after: after);
          if (!_active(epoch)) return;
          _absorb(state, page.messages);
          incoming += _advance(state, page.messages, account.user);
          if (state.before != null &&
              page.messages.isNotEmpty &&
              page.messages.first.id < state.before!) {
            state.before = after == 0 ? null : page.messages.first.id;
          }
          if (state.cursor == after ||
              page.messages.length < HttpChatApi.pageSize) break;
        }
      }
      state.error = null;
    } catch (problem) {
      if (_handleProtected(problem, epoch)) state.error = _kind(problem);
    } finally {
      if (_active(epoch)) {
        if (selected?.id != channel) state.trim();
        state.loading = false;
        _changed();
        if (await _persist() &&
            _active(epoch) &&
            notifications &&
            foreground &&
            incoming > 0 &&
            !state.muted &&
            selected?.id != channel &&
            state.unread > 0) {
          final info = _channels.where((c) => c.id == channel).firstOrNull;
          if (info != null) {
            await alerts.show(account.user, channel, info.name, incoming);
          }
        }
      }
    }
  }

  int _advance(ChannelFeed state, List<Message> rows, String user) {
    final previous = state.cursor!;
    final fresh = {
      for (final m in rows)
        if (m.id > previous) m.id: m
    };
    for (final id in fresh.keys) {
      if (id > state.cursor!) state.cursor = id;
    }
    final count = fresh.values.where((m) => m.author != user).length;
    state.unread += count;
    return count;
  }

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
      await _persist();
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
    if (session == null ||
        text.trim().isEmpty ||
        hasUnconfirmedDraft(channel)) {
      return;
    }
    final item = Outgoing(
      '${DateTime.now().microsecondsSinceEpoch}-${_serial++}',
      text,
      _revisions[channel] ?? 0,
      Delivery.queued,
    );
    feed(channel)._outgoing[item.key] = item;
    _drafts.remove(channel);
    _changed();
    if (await _persist()) await _drain(channel);
  }

  bool hasUnconfirmedDraft(String channel) => feed(channel).outgoing.any(
        (entry) =>
            entry.status == Delivery.unconfirmed &&
            entry.text.trim() == draft(channel).trim(),
      );

  void updateQueued(String id, String key, String text) {
    final queue = feed(id)._outgoing;
    final item = queue[key];
    if (item?.status != Delivery.queued || text.trim().isEmpty) return;
    queue[key] = Outgoing(key, text, item!.revision, Delivery.queued);
    _changed();
    unawaited(_persist());
  }

  Future<void> removeOutgoing(String id, String key) async {
    final queue = feed(id)._outgoing;
    final item = queue[key];
    if (item == null || item.status == Delivery.sending) return;
    queue.remove(key);
    if (item.status == Delivery.unconfirmed && draft(id) == item.text) {
      _drafts.remove(id);
    }
    _changed();
    if (await _persist()) await _drain(id);
  }

  Future<void> retrySend(String channel, String key) async {
    final queue = feed(channel)._outgoing;
    final item = queue[key];
    if (item?.status != Delivery.unconfirmed) return;
    queue[key] = item!.withStatus(Delivery.queued);
    if (draft(channel) == item.text) _drafts.remove(channel);
    _changed();
    if (await _persist()) await _drain(channel);
  }

  Future<void> _drain(String id) async {
    final account = session;
    if (account == null || !foreground) return;
    final epoch = _epoch;
    final state = feed(id);
    if (state.draining) return;
    state.draining = true;
    final queue = state._outgoing;
    try {
      while (_active(epoch) && foreground && queue.isNotEmpty) {
        final head = queue.values.first;
        if (head.status != Delivery.queued) return;
        try {
          await api.channels(account);
        } catch (problem) {
          if (_handleProtected(problem, epoch)) {
            channelsError = state.error = _kind(problem);
            _changed();
          }
          return;
        }
        if (!_active(epoch) || !foreground) return;
        if (queue[head.key] != head) continue;
        queue[head.key] = head.withStatus(Delivery.sending);
        _changed();
        if (!await _persist() || !foreground) {
          queue[head.key] = head;
          if (_active(epoch)) {
            await _persist();
            _changed();
          }
          return;
        }
        if (!_active(epoch)) return;
        try {
          final message = await api.send(account, id, head.text);
          if (!_active(epoch)) return;
          state._merge([message]);
          state._confirmed.add(message.id);
          queue.remove(head.key);
          state.error = null;
        } catch (problem) {
          if (!_active(epoch)) return;
          if (_kind(problem) == FailureKind.unauthorized) {
            queue[head.key] = head;
            unawaited(_persist());
            await signOut(expired: true);
            return;
          }
          queue[head.key] = head.withStatus(Delivery.unconfirmed);
          if ((_revisions[id] ?? 0) == head.revision && draft(id).isEmpty) {
            _drafts[id] = head.text;
          }
        }
        _changed();
        if (!await _persist()) return;
      }
    } finally {
      state.draining = false;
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
        if (!full && !retry && _thumbnails.containsKey(name)) {
          return base64Decode(_thumbnails[name]!);
        }
        final bytes = await api.picture(account, name, full: full);
        if (!full && _active(epoch)) {
          _thumbnails[name] = base64Encode(bytes);
          var size = _thumbnails.values.fold<int>(0, (n, s) => n + s.length);
          while (size > thumbLimit) {
            size -= _thumbnails.remove(_thumbnails.keys.first)!.length;
          }
          unawaited(_persist());
        }
        return bytes;
      } catch (problem) {
        if (_handleProtected(problem, epoch)) _failedPictures.add(key);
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
