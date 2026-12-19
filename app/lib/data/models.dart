import 'dart:convert';

typedef Json = Map<String, dynamic>;

class Session {
  const Session(this.user, this.token);
  final String user;
  final String token;

  factory Session.fromJson(Json json) =>
      Session(json['user'] as String, json['token'] as String);
  Json toJson() => {'user': user, 'token': token};
}

class Channel {
  const Channel(this.id, this.name, this.description);
  final String id;
  final String name;
  final String description;

  factory Channel.fromJson(Json json) => Channel(
        json['id'] as String,
        json['name'] as String,
        json['description'] as String? ?? '',
      );
}

class Message {
  const Message({
    required this.id,
    required this.author,
    required this.time,
    this.text,
    this.image,
  });

  final int id;
  final String author;
  final DateTime time;
  final String? text;
  final String? image;

  factory Message.fromJson(Json json) => Message(
        id: json['id'] as int,
        author: json['author'] as String,
        time: DateTime.parse(json['createdAt'] as String),
        text: json['text'] as String?,
        image: json['image'] as String?,
      );
}

class MessagePage {
  const MessagePage(this.messages, this.before);
  final List<Message> messages;
  final int? before;

  factory MessagePage.fromJson(Json json) => MessagePage(
        List.unmodifiable(
          (json['messages'] as List)
              .map((value) => Message.fromJson(value as Json)),
        ),
        json['nextBefore'] as int?,
      );
}

enum Delivery { sending, sent, unconfirmed }

class Outgoing {
  const Outgoing(this.key, this.text, this.revision, this.status);

  final String key;
  final String text;
  final int revision;
  final Delivery status;

  Outgoing withStatus(Delivery value) => Outgoing(key, text, revision, value);

  Json toJson() => {'id': key, 'text': text, 'revision': revision};

  // Незавершённый запрос после перезапуска нельзя считать доставленным.
  factory Outgoing.restore(Json json) => Outgoing(
        json['id'] as String,
        json['text'] as String,
        json['revision'] as int? ?? -1,
        Delivery.unconfirmed,
      );
}

class LocalData {
  const LocalData({
    this.drafts = const {},
    this.revisions = const {},
    this.outbox = const {},
  });

  final Map<String, String> drafts;
  final Map<String, int> revisions;
  final Map<String, List<Outgoing>> outbox;

  factory LocalData.decode(String value) {
    final json = jsonDecode(value) as Json;
    return LocalData(
      drafts: Map<String, String>.from(json['drafts'] as Map),
      revisions: Map<String, int>.from(json['revisions'] as Map? ?? {}),
      outbox: (json['outbox'] as Json).map(
        (key, value) => MapEntry(
          key,
          (value as List).map((e) => Outgoing.restore(e as Json)).toList(),
        ),
      ),
    );
  }

  String encode() => jsonEncode({
        'drafts': drafts,
        'revisions': revisions,
        'outbox': outbox.map(
          (key, value) => MapEntry(key, value.map((e) => e.toJson()).toList()),
        ),
      });
}
