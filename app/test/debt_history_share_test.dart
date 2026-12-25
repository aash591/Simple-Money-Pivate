import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/people_platform.dart';
import 'package:simple_money/data/debt_history_image.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/debt_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/debt.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/debt_store.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/more/debts/person_debts_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

DebtEntry entry(int i, {String currency = 'INR', String? note}) => DebtEntry(
  id: i,
  personId: 1,
  kind: i.isEven ? DebtKind.repay : DebtKind.borrow,
  date: DateTime(2026, 11, 26).add(Duration(days: i)),
  amountMinor: i.isEven ? 500000 : 1000000,
  currency: currency,
  digits: 2,
  note: note,
);
PersonDebts person(List<DebtEntry> entries) => PersonDebts(
  const DebtPerson(id: 1, name: 'Demo Person', phone: '+910000000000'),
  entries,
);
void validatePng(DebtHistoryImage image) {
  final png = image.png;
  expect(png.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
  final header = ByteData.sublistView(png);
  expect(header.getUint32(16), image.width);
  expect(header.getUint32(20), image.height);
  final compressed = BytesBuilder(copy: false);
  var offset = 8;
  while (offset < png.length) {
    final n = header.getUint32(offset);
    final name = png.sublist(offset + 4, offset + 8);
    final data = Uint8List.sublistView(png, offset + 8, offset + 8 + n);
    expect(
      header.getUint32(offset + 8 + n),
      getCrc32(data, getCrc32(name)),
      reason: ascii.decode(name),
    );
    if (ascii.decode(name) == 'IDAT') compressed.add(data);
    offset += 12 + n;
  }
  expect(offset, png.length);
  final pixels = const ZLibDecoder().decodeBytes(compressed.takeBytes());
  final stride = image.width * 3 + 1;
  expect(pixels.length, image.height * stride);
  for (var row = 0; row < image.height; row++) {
    expect(pixels[row * stride], 2);
  }
}

/// Decode Flate/Up image streams independently and verify every rendered
/// pixel in page order against the full-height PNG's original pixels.
void validatePdf(Uint8List pdf, DebtHistoryImage image) {
  final text = latin1.decode(pdf);
  expect(text.startsWith('%PDF-1.4'), isTrue);
  final png = image.png;
  final data = ByteData.sublistView(png);
  final compressed = BytesBuilder();
  for (var offset = 8; offset < png.length;) {
    final len = data.getUint32(offset);
    if (ascii.decode(png.sublist(offset + 4, offset + 8)) == 'IDAT') {
      compressed.add(png.sublist(offset + 8, offset + 8 + len));
    }
    offset += len + 12;
  }
  final pngRows = const ZLibDecoder().decodeBytes(compressed.takeBytes());
  final pattern = RegExp(
    r'/Subtype /Image /Width (\d+) /Height (\d+) [^>]+>> /Length (\d+) >>\nstream\n',
  );
  final streams = pattern.allMatches(text).toList();
  expect(streams, isNotEmpty);
  final prev = Uint8List(image.width * 3);
  var row = 0;
  final stride = image.width * 3 + 1;
  for (final stream in streams) {
    final width = int.parse(stream.group(1)!);
    final height = int.parse(stream.group(2)!);
    final length = int.parse(stream.group(3)!);
    expect(width, image.width);
    expect(height, lessThanOrEqualTo(1400));
    final page = const ZLibDecoder().decodeBytes(
      pdf.sublist(stream.end, stream.end + length),
    );
    expect(page.length, height * stride);
    final pagePrev = Uint8List(width * 3);
    for (var y = 0; y < height; y++, row++) {
      expect(page[y * stride], 2);
      for (var x = 0; x < width * 3; x++) {
        prev[x] = (prev[x] + pngRows[row * stride + x + 1]) & 255;
        pagePrev[x] = (pagePrev[x] + page[y * stride + x + 1]) & 255;
      }
      if (!listEquals(prev, pagePrev)) fail('Different pixels at row $row');
    }
  }
  expect(row, image.height);
  expect(streams.length, image.height > 1400 ? greaterThan(1) : 1);
  final xref = RegExp(r'startxref\n(\d+)\n%%EOF').firstMatch(text)!;
  expect(text.substring(int.parse(xref.group(1)!)).startsWith('xref'), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'compact statement renders with a dynamic height and valid PNG',
    () async {
      final data = [entry(2, note: 'Repayment for November'), entry(1)];
      final picture = await renderDebtHistoryImage(
        person(data),
        entries: data,
        asOf: DateTime(2026, 12, 25),
      );
      validatePng(picture);
      final codec = await ui.instantiateImageCodec(picture.png);
      final img = (await codec.getNextFrame()).image;
      expect(img.width, 720);
      expect(img.height, picture.height);
      img.dispose();
      codec.dispose();
      final dir = Directory('build/debt-share-qa')..createSync(recursive: true);
      File('${dir.path}/small.png').writeAsBytesSync(picture.png);
      final pdf = await renderDebtHistoryPdf(
        person(data),
        entries: data,
        asOf: DateTime(2026, 12, 25),
      );
      validatePdf(pdf, picture);
      File('${dir.path}/small.pdf').writeAsBytesSync(pdf);
    },
  );
  test('long history exports every row across raster strips beyond GPU texture limit', () async {
    final data = [
      for (var i = 240; i > 0; i--)
        entry(
          i,
          currency: i % 7 == 0 ? 'USD' : 'INR',
          note: 'Synthetic entry $i',
        ),
    ];
    final picture = await renderDebtHistoryImage(
      person(data),
      entries: data,
      asOf: DateTime(2026, 12, 25),
      includeBrandIcon: false,
    );
    expect(picture.height, greaterThan(16384));
    validatePng(picture);
    final dir = Directory('build/debt-share-qa')..createSync(recursive: true);
    File('${dir.path}/long.png').writeAsBytesSync(picture.png);
    final pdf = await renderDebtHistoryPdf(
      person(data),
      entries: data,
      asOf: DateTime(2026, 12, 25),
      includeBrandIcon: false,
    );
    validatePdf(pdf, picture);
    File('${dir.path}/long.pdf').writeAsBytesSync(pdf);
  });
  testWidgets(
    'History sharing offers PNG and lossless PDF with exact MIME types',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(400, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = AppDatabase(NativeDatabase.memory(), false);
      final accounts = AccountStore(AccountRepository(db));
      final cats = CategoryStore(CategoryRepository(db));
      final tx = TransactionStore(TransactionRepository(db), accounts);
      final store = DebtStore(
        DebtRepository(db),
        accountStore: accounts,
        categoryStore: cats,
        transactionStore: tx,
      );
      late int id;
      await tester.runAsync(() async {
        await accounts.load();
        await cats.load();
        await tx.load();
        id = await store.addEntry(
          newPersonName: 'Demo person',
          kind: DebtKind.borrow,
          amountMinor: 1000000,
          currency: 'INR',
          digits: 2,
          date: DateTime(2026, 11, 26),
        );
        await store.addEntry(
          personId: id,
          kind: DebtKind.repay,
          amountMinor: 500000,
          currency: 'INR',
          digits: 2,
          date: DateTime(2026, 12, 2),
        );
        await store.load();
      });
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(PeoplePlatform.channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(PeoplePlatform.channel, null),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.dark),
          home: PersonDebtsScreen(store: store, personId: id),
        ),
      );
      await tester.pumpAndSettle();
      final share = find.byTooltip('Share debt history');
      await tester.scrollUntilVisible(
        share,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(share);
      await tester.pumpAndSettle();
      expect(find.text('PDF document'), findsOneWidget);
      await tester.tap(find.text('PNG image'));
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 40 && calls.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(calls, hasLength(1));
      await tester.pumpAndSettle();
      expect(calls.single.method, 'shareDebtStatement');
      final args = calls.single.arguments as Map;
      expect(args['mime'], 'image/png');
      final png = args['bytes'] as Uint8List;
      expect(png.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
      await tester.tap(share);
      await tester.pumpAndSettle();
      await tester.tap(find.text('PDF document'));
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 60 && calls.length < 2; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(calls, hasLength(2));
      final pdfArgs = calls.last.arguments as Map;
      expect(pdfArgs['mime'], 'application/pdf');
      expect(
        ascii.decode((pdfArgs['bytes'] as Uint8List).sublist(0, 5)),
        '%PDF-',
      );
      expect(
        (await tester.runAsync(() => DebtRepository(db).load()))!
            .single
            .entries
            .length,
        2,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      store.dispose();
      accounts.dispose();
      cats.dispose();
      tx.dispose();
      await tester.runAsync(db.close);
    },
  );
}
