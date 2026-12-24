import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../state/chat_controller.dart';
import 'common.dart';

/// The thumbnail and full-size image have separate futures and separate retry actions.
class ChatPicture extends StatefulWidget {
  const ChatPicture(
      {super.key, required this.model, required this.name, this.full = false});
  final ChatController model;
  final String name;
  final bool full;

  @override
  State<ChatPicture> createState() => _ChatPictureState();
}

class _ChatPictureState extends State<ChatPicture> {
  late Future<Uint8List> data;
  @override
  void initState() {
    super.initState();
    data = widget.model.picture(widget.name, full: widget.full);
  }

  @override
  void didUpdateWidget(ChatPicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.full) data = widget.model.picture(widget.name, full: false);
  }

  void retry() => setState(() {
        data =
            widget.model.picture(widget.name, full: widget.full, retry: true);
      });
  void open() {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (context) => Scaffold(
              appBar: AppBar(
                  title: Text(context.strings.image),
                  leading: IconButton(
                    tooltip: context.strings.closeImage,
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  )),
              body: SafeArea(
                  child: Center(
                      child: ChatPicture(
                model: widget.model,
                name: widget.name,
                full: true,
              ))),
            )));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    Widget failure() => SingleChildScrollView(
        child: Notice(
            message: widget.full ? s.fullOffline : s.imageError, retry: retry));
    final content = FutureBuilder<Uint8List>(
        future: data,
        builder: (context, snap) {
          if (snap.hasError) return failure();
          if (!snap.hasData) return const Center(child: Busy());
          final image = Image.memory(snap.requireData,
              fit: BoxFit.contain,
              semanticLabel: s.image,
              errorBuilder: (context, error, stack) => failure());
          if (widget.full) {
            return InteractiveViewer(
                minScale: 1, maxScale: 5, child: Center(child: image));
          }
          return Semantics(
              button: true,
              label: s.openImage,
              child: InkWell(
                key: ValueKey('thumb-${widget.name}'),
                onTap: open,
                child: image,
              ));
        });
    return widget.full
        ? SizedBox.expand(child: content)
        : SizedBox(width: 210, height: 118, child: content);
  }
}
