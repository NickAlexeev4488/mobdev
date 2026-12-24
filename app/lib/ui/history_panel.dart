import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/models.dart';
import '../state/chat_controller.dart';
import 'common.dart';
import 'picture_view.dart';

class HistoryPanel extends StatefulWidget {
  const HistoryPanel(
      {super.key,
      required this.model,
      required this.channel,
      required this.wide});
  final ChatController model;
  final Channel channel;
  final bool wide;
  @override
  State<HistoryPanel> createState() => _HistoryPanelState();
}

class _HistoryPanelState extends State<HistoryPanel> {
  String get channel => widget.channel.id;
  ChatController get model => widget.model;
  late final ChannelFeed feed;
  late final ScrollController scroll;
  late final TextEditingController editor;
  final focus = FocusNode();

  @override
  void initState() {
    super.initState();
    feed = model.feed(channel);
    editor = TextEditingController(text: model.draft(channel));
    scroll = ScrollController(
        initialScrollOffset: feed.scrollOffset, keepScrollOffset: false)
      ..addListener(rememberPosition);
  }

  void rememberPosition() {
    feed.scrollOffset = scroll.offset;
    if (scroll.offset > 1) {
      feed.ceiling ??= feed.messages.firstOrNull?.id;
    } else if (feed.ceiling != null) {
      setState(() => feed.ceiling = null);
    }
  }

  void checkRead() {
    if (!mounted ||
        !scroll.hasClients ||
        ModalRoute.of(context)?.isCurrent != true) return;
    feed.scrollOffset = scroll.offset;
    if (scroll.offset <= 1) model.markRead(channel);
  }

  Future<void> editQueued(Outgoing item) async {
    final s = context.strings;
    var text = item.text;
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.editQueued),
        scrollable: true,
        content: TextFormField(
            initialValue: text,
            autofocus: true,
            maxLines: 3,
            onChanged: (v) => text = v),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
          FilledButton(
              onPressed: () {
                if (text.trim().isNotEmpty) Navigator.pop(context, text);
              },
              child: Text(s.save)),
        ],
      ),
    );
    if (mounted && value != null) model.updateQueued(channel, item.key, value);
  }

  @override
  void didUpdateWidget(HistoryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final text = model.draft(channel);
    if (editor.text != text) {
      editor.value = TextEditingValue(
          text: text, selection: TextSelection.collapsed(offset: text.length));
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    editor.dispose();
    focus.dispose();
    super.dispose();
  }

  Future<void> confirmRetry(Outgoing item) async {
    final s = context.strings;
    final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              scrollable: true,
              title: Text(s.retryTitle),
              content: Text(s.retryWarning),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(s.cancel)),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(s.retrySend)),
              ],
            ));
    if (yes == true && mounted) await model.retrySend(channel, item.key);
  }

  Widget outgoingCard(Outgoing item) {
    final s = context.strings;
    final pending = item.status == Delivery.sending;
    return Card(
        key: ValueKey(item.key),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.text),
            Semantics(
                liveRegion: true,
                child: Text(pending
                    ? s.sending
                    : item.status == Delivery.queued
                        ? s.queued
                        : s.sendUnknown)),
            if (item.status == Delivery.queued)
              Wrap(children: [
                TextButton(
                    onPressed: () => editQueued(item),
                    child: Text(s.editQueued)),
                TextButton(
                    onPressed: () => model.removeOutgoing(channel, item.key),
                    child: Text(s.cancelQueued)),
              ]),
            if (item.status == Delivery.unconfirmed) ...[
              Text(s.checkHistory),
              Wrap(children: [
                TextButton(
                    onPressed: feed.sending ? null : () => confirmRetry(item),
                    child: Text(s.retrySend)),
                TextButton(
                    onPressed: () {
                      model.editOutgoing(channel, item.key);
                      focus.requestFocus();
                    },
                    child: Text(s.editDraft)),
                TextButton(
                    onPressed: () => model.removeOutgoing(channel, item.key),
                    child: Text(s.removeLocal)),
              ]),
            ],
          ]),
        ));
  }

  Widget bubble(Message m) {
    final colors = Theme.of(context).colorScheme;
    final own = m.author == model.session?.user;
    final time = DateFormat('dd.MM HH:mm').format(m.time.toLocal());
    return Align(
      key: ValueKey('message-${m.id}'),
      alignment: own ? Alignment.centerRight : Alignment.centerLeft,
      child: Card(
        color: own ? colors.primaryContainer : colors.surfaceVariant,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${m.author} · $time',
                    style: Theme.of(context).textTheme.labelMedium),
                if (m.text?.isNotEmpty == true) Text(m.text!),
                if (m.image case final name?)
                  ChatPicture(key: ValueKey(name), model: model, name: name),
                if (feed.status(m.id) == Delivery.sent)
                  Text(context.strings.sent,
                      style: Theme.of(context).textTheme.labelSmall),
              ]),
        ),
      ),
    );
  }

  Widget history() {
    final s = context.strings;
    final out = feed.outgoing, received = feed.messages;
    if (feed.ceiling != null) received.removeWhere((m) => m.id > feed.ceiling!);
    final rows = out.length + received.length;
    return ListView.builder(
      key: ValueKey('history-$channel'),
      controller: scroll,
      reverse: true,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: rows + 1,
      itemBuilder: (context, index) {
        if (index < out.length) return outgoingCard(out[index]);
        if (index < rows) return bubble(received[index - out.length]);
        return Column(children: [
          if (feed.loadingOlder || feed.loading) const Busy(small: true),
          if (feed.olderError != null)
            Notice(message: s.olderError, retry: () => model.older(channel))
          else if (feed.before != null && !feed.loadingOlder)
            TextButton(
                onPressed: feed.loading ? null : () => model.older(channel),
                child: Text(s.previousMessages))
          else if (feed.initialized && rows > 0)
            Text(s.historyStart, style: Theme.of(context).textTheme.labelSmall),
          if (feed.initialized && rows == 0)
            EmptyState(icon: Icons.chat_bubble_outline, title: s.emptyHistory),
        ]);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    if (feed.unread > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => checkRead());
    }
    final canSend = !model.hasUnconfirmedDraft(channel) &&
        model.draft(channel).trim().isNotEmpty;
    return LayoutBuilder(builder: (context, box) {
      final short = box.maxHeight < 250;
      return Column(children: [
        if (widget.wide && !short)
          Row(children: [
            const SizedBox(width: 12),
            Expanded(
                child: Text(widget.channel.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium)),
            IconButton(
                tooltip: s.refresh,
                onPressed: feed.loading || feed.loadingOlder
                    ? null
                    : model.loadChannels,
                icon: const Icon(Icons.refresh)),
            IconButton(
                tooltip: s.closeChat,
                onPressed: model.closeChat,
                icon: const Icon(Icons.close)),
          ]),
        if (!short && (feed.error != null || model.storageError))
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: box.maxHeight * 0.3),
            child: SingleChildScrollView(
                child: Notice(
              message: model.storageError
                  ? s.localError
                  : feed.initialized
                      ? s.cached
                      : s.notLoaded,
              retry: model.loadChannels,
            )),
          ),
        Expanded(
            child: Stack(children: [
          Positioned.fill(child: history()),
          if (feed.ceiling != null &&
              (feed.messages.firstOrNull?.id ?? 0) > feed.ceiling!)
            Align(
                alignment: Alignment.bottomCenter,
                child: FilledButton.icon(
                  icon: const Icon(Icons.arrow_downward),
                  label: Text(s.newMessages),
                  onPressed: () {
                    scroll.jumpTo(0);
                    setState(() => feed.ceiling = null);
                  },
                )),
        ])),
        ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: box.maxHeight * (short ? 0.8 : 0.45)),
          child: SingleChildScrollView(
              child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(children: [
              Expanded(
                  child: TextField(
                      key: const ValueKey('draft'),
                      controller: editor,
                      focusNode: focus,
                      minLines: 1,
                      maxLines: short ? 1 : 3,
                      onChanged: (v) => model.setDraft(channel, v),
                      decoration: InputDecoration(
                          labelText: s.compose, isDense: true))),
              IconButton.filled(
                  key: const ValueKey('send'),
                  tooltip: s.send,
                  onPressed: canSend ? () => model.sendDraft(channel) : null,
                  icon: const Icon(Icons.send)),
            ]),
          )),
        ),
      ]);
    });
  }
}
