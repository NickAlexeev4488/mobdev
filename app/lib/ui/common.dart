import 'package:flutter/material.dart';

import '../data/chat_api.dart';
import '../l10n/generated/app_localizations.dart';

extension StringsOnContext on BuildContext {
  AppLocalizations get strings => AppLocalizations.of(this)!;
}

String errorText(BuildContext context, FailureKind kind) => switch (kind) {
      FailureKind.credentials => context.strings.badCredentials,
      FailureKind.unauthorized => context.strings.sessionExpired,
      FailureKind.network => context.strings.connectionError,
      FailureKind.server => context.strings.serverError,
      FailureKind.storage => context.strings.localError,
    };

class Busy extends StatelessWidget {
  const Busy({super.key, this.small = false});
  final bool small;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: small ? 20 : 32,
        child: CircularProgressIndicator(
          strokeWidth: small ? 2 : 3,
          semanticsLabel: context.strings.loading,
        ),
      );
}

class Notice extends StatelessWidget {
  const Notice(
      {super.key, required this.message, this.retry, this.error = true});
  final String message;
  final VoidCallback? retry;
  final bool error;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: error,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: error ? Theme.of(context).colorScheme.error : null,
                  )),
              if (retry != null)
                TextButton(
                    onPressed: retry, child: Text(context.strings.retry)),
            ],
          ),
        ),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState(
      {super.key, required this.icon, required this.title, this.hint});
  final IconData icon;
  final String title;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 37, color: colors.primary),
          const SizedBox(height: 8),
          Text(title,
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center),
          if (hint != null) Text(hint!, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
