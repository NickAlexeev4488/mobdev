import 'package:contacts/main.dart' as app;
import 'package:flutter/material.dart';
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
  var blocked = false;
  var error = false;
  var checks = 0;
  var settings = 0;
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
    blocked = error = false;
    checks = settings = 0;
    reads.clear();
    versions.clear();
    entries.clear();
    messenger.setMockMethodCallHandler(const MethodChannel('contacts/versions'),
        (call) async {
      checks++;
      if (error) throw PlatformException(code: 'query');
      return {for (final item in entries) item.id: versions[item.id] ?? 1};
    });
    messenger.setMockMethodCallHandler(events, (call) async => null);
    messenger.setMockMethodCallHandler(permissions, (call) async {
      if (call.method == 'openAppSettings') {
        settings++;
        return true;
      }
      final status = granted
          ? PermissionStatus.granted
          : blocked
              ? PermissionStatus.permanentlyDenied
              : PermissionStatus.denied;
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

  testWidgets('Поиск и порядок сохраняются после поворота без чтения книги',
      (tester) async {
    granted = true;
    entries.addAll([
      Contact(id: '1', displayName: 'Марина'),
      Contact(id: '2', displayName: 'Инна'),
      Contact(id: '3', displayName: 'Борис'),
    ]);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(app.contactsApp());
    await tester.pumpAndSettle();
    double y(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(find.text('Найдено: 3'), findsOneWidget);
    expect(y('Борис'), lessThan(y('Марина')));
    final search = find.byType(TextField);
    await tester.enterText(search, ' ИН ');
    await tester.pumpAndSettle();
    expect(find.text('Найдено: 2'), findsOneWidget);
    expect(find.text('Борис'), findsNothing);
    expect(y('Инна'), lessThan(y('Марина')));
    await tester.tap(find.text('А–Я'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    expect(find.text(' ИН '), findsOneWidget);
    expect(find.text('Я–А'), findsOneWidget);
    expect(y('Марина'), lessThan(y('Инна')));
    await tester.enterText(search, 'никого');
    await tester.pumpAndSettle();
    expect(find.text('Контакты не найдены'), findsOneWidget);
    expect(find.text('Найдено: 0'), findsOneWidget);
    expect(find.text('Список контактов пуст'), findsNothing);
    await tester.tap(find.byTooltip('Очистить поиск'));
    await tester.pumpAndSettle();
    expect(find.text('Найдено: 3'), findsOneWidget);
    await tester.tap(find.text('Я–А'));
    await tester.pumpAndSettle();
    expect(y('Борис'), lessThan(y('Марина')));
    expect(checks, 1);
    expect(reads, [null]);
  });

  testWidgets('В списке основной номер и почта, в карточке все данные',
      (tester) async {
    granted = true;
    entries.addAll([
      Contact(
          id: '1',
          displayName: 'Алёна',
          phones: [Phone('111'), Phone('222', isPrimary: true)],
          emails: [Email('a@example.org'), Email('b@example.org')],
          organizations: [Organization(company: 'Студия', title: 'Дизайнер')],
          addresses: [Address('Москва')],
          websites: [Website('example.org')],
          notes: [Note('Коллега')]),
      Contact(
          id: '2',
          displayName: '',
          phones: [Phone(' '), Phone('333')],
          emails: [Email(' ')]),
    ]);
    await tester.pumpWidget(app.contactsApp());
    await tester.pumpAndSettle();
    expect(find.text('222'), findsOneWidget);
    expect(find.text('111'), findsNothing);
    expect(find.text('333'), findsOneWidget);
    expect(find.text('Без имени'), findsOneWidget);
    expect(find.byIcon(Icons.mail_outline), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'алена');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Алёна'));
    await tester.pumpAndSettle();
    for (final value in [
      '111\n222',
      'a@example.org\nb@example.org',
      'Студия, Дизайнер',
      'Москва',
      'example.org',
      'Коллега'
    ]) {
      expect(find.text(value), findsOneWidget);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Найдено: 1'), findsOneWidget);
    expect(checks, 1);
    expect(reads, [null]);
  });

  testWidgets('Настройки, возврат, отзыв разрешения при открытой карточке',
      (tester) async {
    blocked = true;
    entries.add(Contact(id: '1', displayName: 'Иван'));
    await tester.pumpWidget(app.contactsApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Открыть настройки'));
    await tester.pumpAndSettle();
    expect(settings, 1);
    Future<void> resume() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }

    granted = true;
    await resume();
    await resume();
    expect(checks, 1);
    await tester.tap(find.text('Иван'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    granted = false;
    await resume();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Иван'), findsNothing);
    expect(find.text('Нет доступа к контактам'), findsOneWidget);
    expect(reads, [null]);
  });

  testWidgets('Длинный список, клавиатура и обновление активного поиска',
      (tester) async {
    granted = true;
    entries.addAll(
        List.generate(500, (i) => Contact(id: '$i', displayName: 'Имя $i')));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 360);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(app.contactsApp());
    await tester.pumpAndSettle();
    expect(find.text('Найдено: 500'), findsOneWidget);
    expect(find.byType(ListTile).evaluate().length, lessThan(30));
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    await tester.enterText(find.byType(TextField), 'Ира');
    await tester.pumpAndSettle();
    expect(find.text('Контакты не найдены'), findsOneWidget);
    entries.add(Contact(id: '501', displayName: 'Ира'));
    await notifyChange(tester);
    expect(find.byType(ListTile), findsOneWidget);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('Найдено: 1'), findsOneWidget);
    entries.removeLast();
    await notifyChange(tester);
    expect(find.text('Найдено: 0'), findsOneWidget);
    expect(reads, [null, '501']);
  });

  testWidgets('Ошибка чтения и повторная попытка', (tester) async {
    granted = error = true;
    await tester.pumpWidget(app.contactsApp());
    await tester.pumpAndSettle();
    expect(find.text('Не удалось загрузить контакты'), findsOneWidget);
    error = false;
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    expect(find.text('Список контактов пуст'), findsOneWidget);
    expect(find.text('Найдено: 0'), findsOneWidget);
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
    expect(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.text('222')),
        findsOneWidget);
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
    expect(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.text('5550101')),
        findsOneWidget);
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
