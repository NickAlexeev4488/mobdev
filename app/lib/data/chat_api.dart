import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'models.dart';

enum FailureKind { credentials, unauthorized, network, server, storage }

class ChatFailure implements Exception {
  const ChatFailure(this.kind);
  final FailureKind kind;
}

abstract interface class ChatApi {
  Future<Session> login(String user, String password);
  Future<List<Channel>> channels(Session session);
  Future<MessagePage> history(Session session, String channel,
      {int? before, int? after});
  Future<Message> send(Session session, String channel, String text);
  Future<Uint8List> picture(Session session, String name, {required bool full});
}

class HttpChatApi implements ChatApi {
  HttpChatApi(this.base, this.client);

  final Uri base;
  final http.Client client;
  static const pageSize = 20;
  static const timeout = Duration(seconds: 8);

  Uri _uri(List<String> segments, [Map<String, String>? query]) => base.replace(
        pathSegments: [
          ...base.pathSegments.where((s) => s.isNotEmpty),
          ...segments
        ],
        queryParameters: query,
      );

  Future<http.Response> _request(
    Uri uri, {
    Session? session,
    Json? body,
  }) async {
    final headers = {
      if (session != null) 'Authorization': 'Bearer ${session.token}',
      if (body != null) 'Content-Type': 'application/json; charset=utf-8',
    };
    late final http.Response response;
    try {
      final request = body == null
          ? client.get(uri, headers: headers)
          : client.post(uri, headers: headers, body: jsonEncode(body));
      response = await request.timeout(timeout);
    } on TimeoutException {
      throw const ChatFailure(FailureKind.network);
    } on http.ClientException {
      throw const ChatFailure(FailureKind.network);
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    if (response.statusCode == 401) {
      throw ChatFailure(
          session == null ? FailureKind.credentials : FailureKind.unauthorized);
    }
    if (session == null && response.statusCode == 403) {
      throw const ChatFailure(FailureKind.credentials);
    }
    throw const ChatFailure(FailureKind.server);
  }

  T _parse<T>(http.Response response, T Function(dynamic) decode) {
    try {
      return decode(jsonDecode(utf8.decode(response.bodyBytes)));
    } on FormatException {
      throw const ChatFailure(FailureKind.server);
    } on TypeError {
      throw const ChatFailure(FailureKind.server);
    }
  }

  @override
  Future<Session> login(String user, String password) async => _parse(
        await _request(_uri(['login']),
            body: {'user': user, 'password': password}),
        (json) => Session.fromJson(json as Json),
      );

  @override
  Future<List<Channel>> channels(Session session) async => _parse(
        await _request(_uri(['channels']), session: session),
        (json) => List<Channel>.unmodifiable(
          (json as List).map((item) => Channel.fromJson(item as Json)),
        ),
      );

  @override
  Future<MessagePage> history(Session session, String channel,
          {int? before, int? after}) async =>
      _parse(
        await _request(
          _uri([
            'channels',
            channel,
            'messages'
          ], {
            'limit': '$pageSize',
            if (before != null) 'before': '$before',
            if (after != null) 'after': '$after',
          }),
          session: session,
        ),
        (json) => MessagePage.fromJson(json as Json),
      );

  @override
  Future<Message> send(Session session, String channel, String text) async =>
      _parse(
        await _request(_uri(['channels', channel, 'messages']),
            session: session, body: {'text': text}),
        (json) => Message.fromJson(json as Json),
      );

  @override
  Future<Uint8List> picture(Session session, String name,
          {required bool full}) async =>
      (await _request(_uri([full ? 'img' : 'thumb', name]), session: session))
          .bodyBytes;
}
