import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_gen/gen_l10n/strings.dart';
import 'package:permission_handler/permission_handler.dart';

void main() {
  FlutterContacts.config.includeNonVisibleOnAndroid = true;
  runApp(contactsApp());
}

MaterialApp contactsApp() => MaterialApp(
      localizationsDelegates: Strings.localizationsDelegates,
      supportedLocales: Strings.supportedLocales,
      onGenerateTitle: (context) => Strings.of(context)!.title,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.teal),
      home: const ContactsPage(),
    );

class ContactsPage extends StatefulWidget {
  const ContactsPage({super.key});

  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  static const channel = MethodChannel('contacts/versions');
  Map<String, int> versions = {};
  late final AppLifecycleListener lifecycle;
  List<Contact>? contacts;
  PermissionStatus? permission;
  bool busy = false;
  bool failed = false;
  bool dirty = false;

  void onContactsChanged() {
    dirty = true;
    load();
  }

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onResume: load);
    load(request: true);
  }

  @override
  void dispose() {
    if (permission?.isGranted == true) {
      FlutterContacts.removeListener(onContactsChanged);
    }
    lifecycle.dispose();
    super.dispose();
  }

  Future<void> syncContacts() async {
    final current = (await channel.invokeMapMethod<String, int>('read'))!;
    if (!mounted) return;
    final initial = contacts == null;
    final items = contacts ??
        await FlutterContacts.getContacts(withProperties: true, sorted: false);
    final byId = {for (final item in items) item.id: item};
    final updated = <Contact>[];
    for (final id in current.keys) {
      if (!mounted) return;
      var item = byId[id];
      if (!initial && (item == null || versions[id] != current[id])) {
        item = await FlutterContacts.getContact(id,
            withPhoto: false, withThumbnail: false);
      }
      if (item != null) updated.add(item);
    }
    contacts = updated;
    versions = current;
  }

  Future<void> load({bool request = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final access = Permission.contacts;
      final status = request ? await access.request() : await access.status;
      if (!mounted) return;
      final wasGranted = permission?.isGranted == true;
      permission = status;
      if (status.isGranted) {
        if (!wasGranted) FlutterContacts.addListener(onContactsChanged);
        while (mounted && (contacts == null || dirty)) {
          dirty = false;
          await syncContacts();
        }
      } else {
        if (wasGranted) FlutterContacts.removeListener(onContactsChanged);
        contacts = null;
        versions = {};
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (_) {
      dirty = true;
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(strings.title)),
      body: SafeArea(child: content(strings)),
    );
  }

  Widget content(Strings strings) {
    if (failed) return status(strings.error, strings.retry, load);
    final items = contacts;
    if (items == null) {
      if (busy) return const Center(child: CircularProgressIndicator());
      if (permission?.isPermanentlyDenied == true) {
        return status(strings.denied, strings.settings, () async {
          if (!await openAppSettings() && mounted)
            setState(() => failed = true);
        }, strings.explanation);
      }
      return status(strings.denied, strings.allow, () => load(request: true),
          strings.explanation);
    }
    if (items.isEmpty) return Center(child: Text(strings.empty));
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (context, index) {
        final contact = items[index];
        final name = contact.displayName.trim();
        final title = name.isEmpty ? strings.unnamed : name;
        return ListTile(
          leading:
              CircleAvatar(child: Text(title.characters.first.toUpperCase())),
          title: Text(title),
          onTap: () => showDetails(contact, title, strings),
        );
      },
    );
  }

  Widget status(String title, String label, VoidCallback action,
      [String? hint]) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          const Icon(Icons.contacts_outlined, size: 48),
          const SizedBox(height: 16),
          Text(title,
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(hint, textAlign: TextAlign.center),
            ),
          const SizedBox(height: 20),
          FilledButton(onPressed: action, child: Text(label)),
        ]),
      ),
    );
  }

  void showDetails(Contact contact, String title, Strings strings) {
    Widget field(String label, Iterable<String> values) {
      final lines = values
          .map((value) => value.trim())
          .where((v) => v.isNotEmpty)
          .toSet();
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        subtitle: Text(lines.isEmpty ? strings.missing : lines.join('\n')),
      );
    }

    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          field(strings.phone, contact.phones.map((phone) => phone.number)),
          field(strings.email, contact.emails.map((email) => email.address)),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(strings.close)),
        ],
      ),
    );
  }
}
