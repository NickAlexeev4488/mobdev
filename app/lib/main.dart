import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'data/chat_api.dart';
import 'data/local_store.dart';
import 'l10n/generated/app_localizations.dart';
import 'state/chat_controller.dart';
import 'ui/channels_screen.dart';
import 'ui/common.dart';
import 'ui/login_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  const configured = String.fromEnvironment('CHAT_API');
  final local = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? 'http://10.0.2.2:8083'
      : 'http://127.0.0.1:8083';
  runApp(
    ChannelsApp(
      controller: ChatController(
        HttpChatApi(
          Uri.parse(configured.isEmpty ? local : configured),
          http.Client(),
        ),
        PlatformLocalStore(),
      ),
    ),
  );
}

class ChannelsApp extends StatefulWidget {
  const ChannelsApp({super.key, required this.controller});
  final ChatController controller;

  @override
  State<ChannelsApp> createState() => _ChannelsAppState();
}

class _ChannelsAppState extends State<ChannelsApp> with WidgetsBindingObserver {
  Timer? _timer;
  final _navigator = GlobalKey<NavigatorState>();
  bool _wasSignedIn = false;

  ChatController get model => widget.controller;

  @override
  void initState() {
    super.initState();
    model.addListener(_sessionChanged);
    WidgetsBinding.instance.addObserver(this);
    _schedule();
    unawaited(model.alerts.listen((user, id) {
      if (!mounted) return;
      _navigator.currentState?.popUntil((route) => route.isFirst);
      model.tapped(user, id);
    }));
    unawaited(model.restore());
  }

  void _schedule() {
    _timer?.cancel();
    if (model.foreground) {
      _timer = Timer.periodic(
          const Duration(seconds: 30), (_) => model.loadChannels());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (active == model.foreground) return;
    model.foreground = active;
    _schedule();
    if (active) unawaited(model.loadChannels());
  }

  void _sessionChanged() {
    final signedIn = model.session != null;
    if (_wasSignedIn && !signedIn) {
      // Любая 401 закрывает и просмотр медиа, и диалог повтора.
      _navigator.currentState?.popUntil((route) => route.isFirst);
    }
    _wasSignedIn = signedIn;
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    model.alerts.detach();
    model.removeListener(_sessionChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        navigatorKey: _navigator,
        debugShowCheckedModeBanner: false,
        onGenerateTitle: (context) => context.strings.appTitle,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(
          useMaterial3: true,
          fontFamily: 'LabRoboto',
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1F7164)),
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(),
          ),
        ),
        home: ListenableBuilder(
          listenable: model,
          builder: (context, _) {
            if (model.restoring) {
              return const Scaffold(body: Center(child: Busy()));
            }
            if (model.session == null) return LoginScreen(model: model);
            return ChannelsScreen(
                key: ValueKey(model.session!.user), model: model);
          },
        ),
      );
}
