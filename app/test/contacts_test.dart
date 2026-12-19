import 'package:contacts/main.dart' as app;
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
  const contacts = MethodChannel('github.com/QuisApp/flutter_contacts');
  const events = MethodChannel('github.com/QuisApp/flutter_contacts/events');
  var granted = false;
  final reads = <String?>[];
  final versions = <String, int>{};
  final entries = <Contact>[];

  Future<void> notifyChange(WidgetTester tester) async {
    await messenger.handlePlatformMessage(
        events.name, events.codec.encodeSuccessEnvelope(true), null);
    await tester.pumpAndSettle();
  }

  setUp(() {
    granted = false;
    reads.clear();
    versions.clear();
    entries.clear();
    messenger.setMockMethodCallHandler(
        const MethodChannel('contacts/versions'),
        (call) async =>
            {for (final item in entries) item.id: versions[item.id] ?? 1});
    messenger.setMockMethodCallHandler(events, (call) async => null);
    messenger.setMockMethodCallHandler(permissions, (call) async {
      final status =
          granted ? PermissionStatus.granted : PermissionStatus.denied;
      if (call.method == 'requestPermissions') {
        return {Permission.contacts.value: status.index};
      }
      return status.index;
    });
    messenger.setMockMethodCallHandler(contacts, (call) async {
      final id = call.arguments[0] as String?;
      reads.add(id);
      return [
        for (final item in entries)
          if (id == null || item.id == id) item.toJson()
      ];
    });
  });

  testWidgets(
      'Загружается только новый контакт, повторное событие пропускается',
      (tester) async {
    granted = true;
    entries.add(Contact(id: '1', displayName: 'Иван'));
    await tester.pumpWidget(app.contactsApp());
    await tester.pumpAndSettle();
    entries.insert(0, Contact(id: '2', displayName: 'Анна'));
    await notifyChange(tester);
    await notifyChange(tester);
    expect(find.text('Иван'), findsOneWidget);
    expect(find.text('Анна'), findsOneWidget);
    expect(reads, [null, '2']);
  });

  testWidgets(
      'Обновляется только изменённый номер, удаление не требует чтения карточек',
      (tester) async {
    granted = true;
    entries.add(Contact(id: '1', displayName: 'Иван'));
    entries.add(Contact(id: '2', displayName: 'Мария', phones: [Phone('111')]));
    await tester.pumpWidget(app.contactsApp());
    await tester.pumpAndSettle();
    entries.last.phones = [Phone('222')];
    versions['2'] = 2;
    await notifyChange(tester);
    await tester.tap(find.text('Мария'));
    await tester.pumpAndSettle();
    expect(find.text('222'), findsOneWidget);
    await tester.tap(find.text('Закрыть'));
    await tester.pumpAndSettle();
    entries.removeLast();
    await notifyChange(tester);
    expect(find.text('Мария'), findsNothing);
    expect(find.text('Иван'), findsOneWidget);
    expect(reads, [null, '2']);
  });

  testWidgets('Отказ и пустая книга отображаются по-разному', (tester) async {
    await tester.pumpWidget(app.contactsApp());
    await tester.pumpAndSettle();
    expect(find.text('Нет доступа к контактам'), findsOneWidget);
    expect(reads, isEmpty);
    granted = true;
    await tester.tap(find.text('Разрешить доступ'));
    await tester.pumpAndSettle();
    expect(find.text('Список контактов пуст'), findsOneWidget);
    expect(reads, [null]);
  });

  testWidgets('Карточка и поворот используют уже загруженный список',
      (tester) async {
    granted = true;
    entries.add(Contact(displayName: 'Анна', phones: [Phone('5550101')]));
    await tester.pumpWidget(app.contactsApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Анна'));
    await tester.pumpAndSettle();
    expect(find.text('5550101'), findsOneWidget);
    expect(find.text('Нет данных'), findsOneWidget);
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Закрыть'));
    await tester.pumpAndSettle();
    expect(find.text('Анна'), findsOneWidget);
    expect(reads, [null]);
  });
}
