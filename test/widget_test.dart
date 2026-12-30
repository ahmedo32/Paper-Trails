import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'package:paper_trails/models/ocr_result.dart';
import 'package:paper_trails/pages/home_page.dart';
import 'package:paper_trails/pages/records_page.dart';
import 'package:paper_trails/pages/result_page.dart';
import 'package:paper_trails/pages/settings_page.dart';
import 'package:paper_trails/services/notification_service.dart';
import 'package:paper_trails/services/ocr_client.dart';
import 'package:paper_trails/services/pdf_service.dart';
import 'package:paper_trails/services/text_cleanup.dart';
import 'package:paper_trails/theme/theme_provider.dart';

/// Answers a platform channel with [reply] and records the calls made to it.
List<MethodCall> mockChannel(
    String name, Object? Function(MethodCall call) reply) {
  final calls = <MethodCall>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final channel = MethodChannel(name);
  messenger.setMockMethodCallHandler(channel, (call) async {
    calls.add(call);
    return reply(call);
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return calls;
}

List<MethodCall> mockNotifications() => mockChannel(
    'dexterous.com/flutter/local_notifications',
    (call) => call.method == 'requestPermission' ? true : null);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('cleanOcrText keeps punctuation, numbers and line breaks', () {
    expect(
      cleanOcrText('Hello.World is 3.14 .\nsecond   he1lo ancl more !'),
      'Hello.World is 3.14.\nsecond hello and more!',
    );
  });

  test('OCRClient returns null on backend errors so OCR can fall back',
      () async {
    final client = OCRClient(
      endpoint: 'http://localhost/ocr',
      client: MockClient((_) async => http.Response('{"error":"x"}', 500)),
    );
    expect(await client.extractText(Uint8List(1)), isNull);
  });

  group('PdfService', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('paper_trails_test');
      File('${dir.path}/unrelated.pdf').writeAsStringSync('private');
    });

    tearDown(() => dir.delete(recursive: true));

    test('text-only export returns just the file it wrote', () async {
      SharedPreferences.setMockInitialValues(
          {'exportFormat': ExportFormat.text.index});
      final files = await PdfService.buildDocument(['a'], directory: dir);
      expect(files.single.path, endsWith('.txt'));
    });

    test('PDF export handles Turkish text longer than one sheet', () async {
      SharedPreferences.setMockInitialValues(
          {'fileNamePattern': 'ders/1_{date}'});
      final long = List.filled(200, 'ığüşöç İĞÜŞÖÇ').join('\n');
      final files = await PdfService.buildDocument([long], directory: dir);
      expect(files.single.lengthSync(), greaterThan(1000));
    });
  });

  test('filterRecords matches tags and combines the lecture filter', () {
    OCRResult record(String time, String lecture) => OCRResult(
        imagePath: '',
        text: 'note',
        timestamp: time,
        lectureCode: lecture,
        tags: ['exam']);
    final result = filterRecords(
      [
        record('2026-01-01', 'CS1'),
        record('2026-01-02', 'CS1'),
        record('2026-01-03', 'MATH'),
      ],
      query: 'EXAM',
      lecture: 'CS1',
    );
    expect(result.map((r) => r.timestamp), ['2026-01-02', '2026-01-01']);
  });

  test('notifications follow the Settings switches', () async {
    final calls = mockNotifications();
    Iterable<MethodCall> shown() => calls.where((c) => c.method == 'show');

    SharedPreferences.setMockInitialValues({'notifications_enabled': false});
    await NotificationService.notify(NotificationKind.ocrComplete, 'done');
    SharedPreferences.setMockInitialValues({'notify_export': false});
    await NotificationService.notify(NotificationKind.export, 'done');
    expect(shown(), isEmpty);

    SharedPreferences.setMockInitialValues({'notification_sound': false});
    await NotificationService.notify(NotificationKind.ocrComplete, 'done');
    final details = shown().single.arguments['platformSpecifics'] as Map;
    expect(details['playSound'], isFalse);
    expect(details['enableVibration'], isTrue);
    expect(details['channelId'], 'alerts_sound_false_vibrate_true');
  });

  for (final autoSave in [true, false]) {
    testWidgets('a scan is stored exactly once with Auto-Save $autoSave',
        (tester) async {
      SharedPreferences.setMockInitialValues({'autoSave': autoSave});
      dotenv.testLoad(fileInput: 'BACKEND_URL=http://localhost/ocr');
      final dir = Directory.systemTemp.createTempSync('paper_trails_scan');
      addTearDown(() => dir.deleteSync(recursive: true));
      final image = File('${dir.path}/scan.png')
        ..writeAsBytesSync(base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
            '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='));
      mockNotifications();
      mockChannel('plugins.flutter.io/path_provider', (_) => dir.path);
      databaseFactoryOrNull = databaseFactorySqflitePlugin;
      final db = mockChannel(
          'com.tekartik.sqflite',
          (call) => switch (call.method) {
                'openDatabase' => {'id': 1},
                'query' => [
                    {'user_version': 3}
                  ],
                'insert' => 7,
                'update' => 1,
                _ => null,
              });
      int count(String method) => db.where((c) => c.method == method).length;
      // File and database work needs real time, not the test's fake clock.
      Future<void> pumpUntil(Finder finder) async {
        for (var i = 0; i < 50 && finder.evaluate().isEmpty; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(finder, findsOneWidget);
      }

      MockClient server() => MockClient(
          (_) async => http.Response('{"text":"Hello world"}', 200));

      await http.runWithClient(() async {
        await tester.pumpWidget(MaterialApp(
          // '/result' sits on top of '/', so there's a page to return to.
          initialRoute: '/result',
          onGenerateRoute: (settings) => MaterialPageRoute(
            settings: RouteSettings(arguments: image),
            builder: (_) => settings.name == '/result'
                ? const ResultPage()
                : const Scaffold(),
          ),
        ));
        await pumpUntil(find.byType(SavePageDialog));
      }, server);

      expect(count('insert'), autoSave ? 1 : 0);
      expect(find.text(autoSave ? 'Page Saved' : 'Save Page'), findsOneWidget);

      // Scan a second page, then save both.
      final second = image.copySync('${dir.path}/scan2.png');
      mockChannel('plugins.flutter.io/image_picker', (_) => second.path);
      await http.runWithClient(() async {
        await tester.tap(find.text('Add Page'));
        await tester.pump(const Duration(seconds: 1));
        await pumpUntil(find.byType(SavePageDialog));
      }, server);
      expect(count('insert'), autoSave ? 2 : 0);

      await tester.enterText(
          find.widgetWithText(TextFormField, 'Lecture Code'), 'cs1');
      await tester.tap(find.text('Save & Close'));
      await pumpUntil(find.text('2 pages saved'));

      expect(count('insert'), 2);
      // Add Page updates the first record; Save & Close updates both.
      expect(count('update'), autoSave ? 3 : 0);
      final writes = db
          .where((c) => c.method == (autoSave ? 'update' : 'insert'))
          .toList();
      for (final write in writes.sublist(writes.length - 2)) {
        expect(write.arguments['arguments'], contains('CS1'));
      }
    });
  }

  testWidgets('home and settings lay out on a small phone', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'fileNamePattern': 'mine_{date}'});

    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => ThemeProvider(),
      child: MaterialApp(
        home: const HomePage(),
        routes: {'/settings': (_) => const SettingsPage()},
      ),
    ));
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('mine_{date}'), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.scrollUntilVisible(find.text('About This App'), 300,
        scrollable: find.byType(Scrollable).first);
    expect(tester.takeException(), isNull);
  });
}
