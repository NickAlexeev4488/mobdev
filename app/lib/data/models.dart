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
  const Channel(this.id, this.name, this.description, [this.latestId]);
  final int? latestId;
  final String id;
  final String name;
  final String description;

  factory Channel.fromJson(Json json) => Channel(
        json['id'] as String,
        json['name'] as String,
        json['description'] as String? ?? '',
        json['latestId'] as int?,
      );

  Json toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'latestId': latestId
      };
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

  Json toJson() => {
        'id': id,
        'author': author,
        'createdAt': time.toIso8601String(),
        'text': text,
        'image': image
      };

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

enum Delivery { queued, sending, sent, unconfirmed }

class Outgoing {
  const Outgoing(this.key, this.text, this.revision, this.status);

  final String key;
  final String text;
  final int revision;
  final Delivery status;

  Outgoing withStatus(Delivery value) => Outgoing(key, text, revision, value);

  Json toJson() =>
      {'id': key, 'text': text, 'revision': revision, 'status': status.name};

  // Незавершённый запрос после перезапуска нельзя считать доставленным.
  factory Outgoing.restore(Json json) => Outgoing(
        json['id'] as String,
        json['text'] as String,
        json['revision'] as int? ?? -1,
        json['status'] == 'queued' ? Delivery.queued : Delivery.unconfirmed,
      );
}

class LocalData {
  const LocalData({
    this.drafts = const {},
    this.revisions = const {},
    this.outbox = const {},
    this.channels,
    this.feeds = const {},
    this.thumbnails = const {},
    this.notifications = false,
  });

  final Map<String, String> drafts;
  final Map<String, int> revisions;
  final Map<String, List<Outgoing>> outbox;
  final List<Channel>? channels;
  final Map<String, Json> feeds;
  final Map<String, String> thumbnails;
  final bool notifications;

  factory LocalData.decode(String value) {
    final json = jsonDecode(value) as Json;
    return LocalData(
      channels: (json['channels'] as List?)
          ?.map((e) => Channel.fromJson(e as Json))
          .toList(),
      feeds: Map<String, Json>.from(json['feeds'] as Map? ?? {}),
      thumbnails: Map<String, String>.from(json['thumbnails'] as Map? ?? {}),
      notifications: json['notifications'] == true,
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
        'channels': channels?.map((c) => c.toJson()).toList(),
        'feeds': feeds,
        'thumbnails': thumbnails,
        'notifications': notifications,
        'drafts': drafts,
        'revisions': revisions,
        'outbox': outbox.map(
          (key, value) => MapEntry(key, value.map((e) => e.toJson()).toList()),
        ),
      });
}
