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
  });
  testWidgets(
    'History share button hands original PNG to the document platform',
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
      for (var i = 0; i < 40 && calls.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(calls, hasLength(1));
      await tester.pumpAndSettle();
      expect(calls.single.method, 'shareDebtStatement');
      final png = (calls.single.arguments as Map)['png'] as Uint8List;
      expect(png.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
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
