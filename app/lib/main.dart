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
      debugShowCheckedModeBanner: false,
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
  final search = TextEditingController();
  Map<String, int> versions = {};
  Map<String, String> names = {};
  late final AppLifecycleListener lifecycle;
  List<Contact>? contacts;
  List<Contact> matches = [];
  bool descending = false;
  PermissionStatus? permission;
  bool busy = false;
  bool failed = false;
  bool dirty = false;

  String nameOf(Contact contact) {
    final name = contact.displayName.trim();
    return name.isEmpty ? Strings.of(context)!.unnamed : name;
  }

  String normalized(String text) =>
      text.trim().toLowerCase().replaceAll('ё', 'е');

  void filter() {
    final query = normalized(search.text);
    final all = contacts ?? const <Contact>[];
    matches = query.isEmpty
        ? all
        : all.where((c) => names[c.id]!.contains(query)).toList();
  }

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
    search.dispose();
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
    if (!mounted) return;
    names = {for (final c in updated) c.id: normalized(nameOf(c))};
    updated.sort((a, b) {
      final order = names[a.id]!.compareTo(names[b.id]!);
      return order != 0 ? order : a.id.compareTo(b.id);
    });
    contacts = updated;
    versions = current;
    filter();
  }

  void revoke(PermissionStatus status) {
    if (permission?.isGranted == true) {
      FlutterContacts.removeListener(onContactsChanged);
    }
    permission = status;
    contacts = null;
    versions = {};
    names = {};
    matches = [];
    search.clear();
    Navigator.of(context).popUntil((route) => route.isFirst);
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
      if (status.isGranted) {
        if (permission?.isGranted != true)
          FlutterContacts.addListener(onContactsChanged);
        permission = status;
        while (mounted && (contacts == null || dirty)) {
          dirty = false;
          await syncContacts();
        }
      } else {
        revoke(status);
      }
    } catch (_) {
      dirty = true;
      failed = true;
      if (mounted && permission?.isGranted == true) {
        final status = await Permission.contacts.status
            .then<PermissionStatus?>((s) => s, onError: (_) => null);
        if (mounted && status != null && !status.isGranted) {
          revoke(status);
          failed = false;
        }
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context)!;
    final compact = MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        220;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: compact
          ? null
          : AppBar(
              backgroundColor: Colors.white,
              title: Text(strings.title,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              actions: [
                if (contacts != null && !failed)
                  Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: Text(strings.found(matches.length),
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w600)),
                  )
              ],
            ),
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
    return Column(children: [
      searchBar(strings),
      const Divider(height: 1),
      Expanded(
        child: matches.isEmpty
            ? Center(child: Text(strings.noResults))
            : ListView.builder(
                key: ValueKey((search.text, descending)),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                itemCount: matches.length,
                itemBuilder: (context, index) {
                  final i = descending ? matches.length - 1 - index : index;
                  return contactRow(matches[i], strings);
                },
              ),
      ),
    ]);
  }

  Widget searchBar(Strings strings) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 12, 10),
      child: Row(children: [
        Expanded(
          child: TextField(
            controller: search,
            onChanged: (_) => setState(filter),
            textInputAction: TextInputAction.search,
            autocorrect: false,
            decoration: InputDecoration(
              hintText: strings.search,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: strings.clear,
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        search.clear();
                        setState(filter);
                      },
                    ),
              filled: true,
              fillColor: const Color(0xffeff5f4),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none),
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: descending ? strings.sortAscending : strings.sortDescending,
          child: TextButton.icon(
            onPressed: () => setState(() => descending = !descending),
            icon: Icon(descending ? Icons.arrow_upward : Icons.arrow_downward,
                size: 18),
            label: Text(descending ? strings.descending : strings.ascending),
          ),
        ),
      ]),
    );
  }

  Widget contactRow(Contact contact, Strings strings) {
    final title = nameOf(contact);
    final phones = contact.phones.where((p) => p.number.trim().isNotEmpty);
    final primary =
        phones.where((p) => p.isPrimary).firstOrNull ?? phones.firstOrNull;
    return ListTile(
      leading: CircleAvatar(child: Text(title.characters.first.toUpperCase())),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: primary == null
          ? null
          : Text(primary.number.trim(),
              maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: contact.emails.any((e) => e.address.trim().isNotEmpty)
          ? Icon(Icons.mail_outline,
              semanticLabel: strings.hasEmail,
              color: Theme.of(context).colorScheme.primary)
          : null,
      onTap: () => showDetails(contact, title, strings),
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
    FocusScope.of(context).unfocus();
    Widget field(String label, Iterable<String> values,
        {bool optional = true}) {
      final lines = values
          .map((value) => value.trim())
          .where((v) => v.isNotEmpty)
          .toSet();
      if (optional && lines.isEmpty) return const SizedBox.shrink();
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
          field(strings.phone, contact.phones.map((phone) => phone.number),
              optional: false),
          field(strings.email, contact.emails.map((email) => email.address),
              optional: false),
          field(strings.nickname, [contact.name.nickname]),
          field(
              strings.work,
              contact.organizations.map((o) => [
                    o.company,
                    o.department,
                    o.title,
                    o.jobDescription,
                    o.officeLocation
                  ].where((s) => s.trim().isNotEmpty).join(', '))),
          field(strings.address, contact.addresses.map((a) => a.address)),
          field(strings.website, contact.websites.map((w) => w.url)),
          field(strings.social, contact.socialMedias.map((s) => s.userName)),
          field(
              strings.dates,
              contact.events.map((e) => [
                    e.day.toString().padLeft(2, '0'),
                    e.month.toString().padLeft(2, '0'),
                    if (e.year != null) e.year
                  ].join('.'))),
          field(strings.note, contact.notes.map((n) => n.note)),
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
