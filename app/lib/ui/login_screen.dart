import 'package:flutter/material.dart';

import '../state/chat_controller.dart';
import 'common.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.model});
  final ChatController model;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _user = TextEditingController();
  final _password = TextEditingController();
  bool _hidden = true;
  ChatController get model => widget.model;

  void _submit() {
    if (model.signingIn ||
        model.changingAccount ||
        !_form.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    model.signIn(_user.text, _password.text);
    _password.clear();
  }

  @override
  void dispose() {
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final theme = Theme.of(context);
    final busy = model.signingIn || model.changingAccount;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Form(
                    key: _form,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: CircleAvatar(
                            radius: 25,
                            backgroundColor: theme.colorScheme.primary,
                            foregroundColor: theme.colorScheme.onPrimary,
                            child: const Icon(Icons.forum_outlined),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(s.loginTitle,
                            style: theme.textTheme.headlineSmall),
                        const SizedBox(height: 4),
                        Text(s.loginIntro),
                        const SizedBox(height: 20),
                        TextFormField(
                          key: const ValueKey('login'),
                          controller: _user,
                          enabled: !busy,
                          decoration: InputDecoration(
                              labelText: s.login,
                              prefixIcon: const Icon(Icons.person_outline)),
                          textInputAction: TextInputAction.next,
                          validator: (value) => value?.trim().isNotEmpty == true
                              ? null
                              : s.requiredFields,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const ValueKey('password'),
                          controller: _password,
                          enabled: !busy,
                          obscureText: _hidden,
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: InputDecoration(
                            labelText: s.password,
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              tooltip:
                                  _hidden ? s.showPassword : s.hidePassword,
                              onPressed: busy
                                  ? null
                                  : () => setState(() => _hidden = !_hidden),
                              icon: Icon(_hidden
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined),
                            ),
                          ),
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _submit(),
                          validator: (value) => value?.isNotEmpty == true
                              ? null
                              : s.requiredFields,
                        ),
                        if (model.loginError case final error?)
                          Notice(message: errorText(context, error)),
                        if (model.storageError) Notice(message: s.localError),
                        const SizedBox(height: 14),
                        FilledButton(
                          onPressed: busy ? null : _submit,
                          child:
                              busy ? const Busy(small: true) : Text(s.signIn),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
