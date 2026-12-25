import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/sms_corrections.dart';
import 'package:simple_money/domain/category.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_bank_sms_parser/universal_bank_sms_parser.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/user_sms_rules.dart';
import 'package:simple_money/ui/more/smart_tracking/sms/teach_sms_sheet.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  testWidgets('choose category in shared picker, then teach and remember it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory(), false);
    addTearDown(() => tester.runAsync(db.close));
    await tester.runAsync(() async {
      await CategoryRepository(db)
          .save(name: 'Workplace expenses', type: CategoryType.expense);
      for (final font in ['Manrope', 'Inter']) {
        final bytes = await File('assets/fonts/$font.ttf').readAsBytes();
        await (FontLoader(
          font,
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
      final fallback = await File('assets/fonts/Inter.ttf').readAsBytes();
      await (FontLoader(
        'Roboto',
      )..addFont(Future.value(ByteData.sublistView(fallback)))).load();
      final icons = File(
        'build/unit_test_assets/fonts/MaterialIcons-Regular.otf',
      );
      if (await icons.exists()) {
        final bytes = await icons.readAsBytes();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
    });
    final boundary = GlobalKey();
    int? taught;
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(Brightness.dark, style: AppStyle.simple),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => taught = await showTeachSmsSheet(
                  context,
                  database: db,
                  message: BankSms(
                    sender: 'VM-ZYXBNK-S',
                    body: 'Rs 2,476.00 debited from A/c XX1234 to ASIANET on 22-11-26. -Zyx Bank',
                    receivedAt: DateTime(2026, 11, 22),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Money out'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('teach-word-1')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('teach-word-7')));
    await tester.pump();
    final account = find.byKey(const Key('teach-field-account'));
    await tester.ensureVisible(account);
    await tester.tap(account);
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('teach-word-5')));
    await tester.tap(find.byKey(const Key('teach-word-5')));
    await tester.pump();
    final choice = find.byKey(const Key('teach-category'));
    await tester.ensureVisible(choice);
    await tester.tap(choice);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Workplace expenses'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Workplace expenses'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use Workplace expenses only'));
    await tester.pumpAndSettle();
    expect(find.text('Workplace expenses'), findsOneWidget);
    await tester.runAsync(() async {
      final render =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await render.toImage(pixelRatio: 1);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('build/teach-sms-preview/category.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Teach'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 700)),
    );
    await tester.pumpAndSettle();
    expect(taught, 1);
    final rule = (await tester.runAsync(
      () => UserSmsRuleRepository(db).load(),
    ))!.single;
    final saved = await tester.runAsync(
      () => SmsCorrectionRepository(db).find(
        'ZYXBNK',
        userSmsRuleId(
          rule.bankName,
          rule.id,
          country: ruleCountry(rule.format),
        ),
      ),
    );
    expect(saved?.categoryId, isNotNull);
  });
}
