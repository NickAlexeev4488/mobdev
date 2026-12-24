import 'package:flutter/material.dart';

import '../state/chat_controller.dart';
import 'common.dart';
import 'history_panel.dart';

class ChannelsScreen extends StatelessWidget {
  const ChannelsScreen({super.key, required this.model});
  final ChatController model;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
    final selected = model.selected;
    final showList = wide || selected == null;
    final s = context.strings;
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: selected == null,
      onPopInvoked: (didPop) {
        if (!didPop && model.selected != null) model.closeChat();
      },
      child: Scaffold(
        backgroundColor: colors.surface,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: colors.surfaceVariant,
          leading: !wide && selected != null
              ? IconButton(
                  onPressed: model.closeChat,
                  tooltip: s.backToChannels,
                  icon: const Icon(Icons.arrow_back),
                )
              : null,
          title: Text(wide ? s.appTitle : selected?.name ?? s.appTitle,
              overflow: TextOverflow.ellipsis),
          actions: [
            if (!wide && selected != null)
              IconButton(
                tooltip: s.refresh,
                onPressed: model.feed(selected.id).loading ||
                        model.feed(selected.id).loadingOlder
                    ? null
                    : model.loadChannels,
                icon: const Icon(Icons.refresh),
              )
            else ...[
              IconButton(
                tooltip: model.notifications ? s.disableAlerts : s.enableAlerts,
                icon: Icon(model.notifications
                    ? Icons.notifications_active
                    : Icons.notifications_none),
                onPressed: () async {
                  if (!await model.toggleAlerts() && context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(s.deniedAlerts)));
                  }
                },
              ),
              IconButton(
                tooltip: s.refresh,
                onPressed: model.channelsLoading ? null : model.loadChannels,
                icon: const Icon(Icons.refresh),
              ),
              IconButton(
                tooltip: s.logout,
                onPressed: model.signOut,
                icon: const Icon(Icons.logout),
              ),
            ],
          ],
        ),
        body: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final sidebar = wide
                  ? (constraints.maxWidth * 0.34).clamp(206.0, 320.0).toDouble()
                  : showList
                      ? constraints.maxWidth
                      : 0.0;
              // Позиция HistoryPanel в дереве постоянна при повороте устройства.
              return Row(
                children: [
                  SizedBox(
                    width: sidebar,
                    child: showList
                        ? _ChannelList(model: model, showSelection: wide)
                        : null,
                  ),
                  SizedBox(
                    width: wide ? 1 : 0,
                    child: const VerticalDivider(width: 1),
                  ),
                  Expanded(
                    child: !wide && selected == null
                        ? const SizedBox.shrink()
                        : (selected == null
                            ? Center(
                                child: SingleChildScrollView(
                                    child: EmptyState(
                                icon: Icons.forum_outlined,
                                title: s.chooseChannel,
                                hint: s.chooseHint,
                              )))
                            : HistoryPanel(
                                key: ValueKey(selected.id),
                                model: model,
                                channel: selected,
                                wide: wide)),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ChannelList extends StatelessWidget {
  const _ChannelList({required this.model, required this.showSelection});

  final ChatController model;
  final bool showSelection;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final colors = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: model.loadChannels,
      child: ListView(
        key: const PageStorageKey('channels-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(10),
        children: [
          if (model.storageError) Notice(message: s.localError),
          if (model.channelsError case final error?)
            Notice(
                message:
                    model.channelsLoaded ? s.cached : errorText(context, error),
                retry: model.loadChannels),
          if (model.channelsLoading)
            Padding(
              padding: const EdgeInsets.all(12),
              child: model.channelsLoaded
                  ? LinearProgressIndicator(semanticsLabel: s.loading)
                  : const Center(child: Busy()),
            ),
          if (model.channelsLoaded)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 7),
              child: Text(s.channelCount(model.channels.length),
                  style: Theme.of(context).textTheme.labelLarge),
            ),
          if (model.channelsLoaded && model.channels.isEmpty)
            EmptyState(icon: Icons.inbox_outlined, title: s.emptyChannels),
          for (final channel in model.channels)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                minLeadingWidth: 24,
                horizontalTitleGap: 10,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                selected: showSelection && model.selected?.id == channel.id,
                selectedTileColor: colors.primaryContainer,
                leading: Badge(
                  isLabelVisible: model.feed(channel.id).unread > 0,
                  label: Text('${model.feed(channel.id).unread}'),
                  child: const Icon(Icons.tag),
                ),
                trailing: IconButton(
                  tooltip: model.feed(channel.id).muted ? s.unmute : s.mute,
                  icon: Icon(model.feed(channel.id).muted
                      ? Icons.notifications_off_outlined
                      : Icons.notifications_outlined),
                  onPressed: () => model.toggleMute(channel.id),
                ),
                title: Text(channel.name,
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  model.draft(channel.id).trim().isNotEmpty
                      ? s.draftMarker
                      : channel.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => model.open(channel),
              ),
            ),
        ],
      ),
    );
  }
}
