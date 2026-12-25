import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/sms_corrections.dart';
import 'package:simple_money/domain/category.dart';
import 'package:simple_money/domain/account.dart';
import 'package:simple_money/domain/loan.dart';
import 'package:simple_money/data/bank_sms_parser.dart';
import 'package:simple_money/data/agent/agent_suggestion_repository.dart';
import 'package:simple_money/data/repositories/sms_import_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';

import 'dart:convert';

import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/loan_repository.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_bank_sms_parser/universal_bank_sms_parser.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/user_sms_rules.dart';
import 'package:simple_money/ui/more/smart_tracking/sms/teach_sms_sheet.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  test('MCP loan teaching is scoped to the exact pair and approval only maps', () async {
    final db = AppDatabase(NativeDatabase.memory(), false);
    addTearDown(db.close);
    final account = await AccountRepository(db).save(
      name: 'Paying current',
      currency: 'INR',
      digits: 2,
      openingBalance: 10000000,
      type: AccountType.bank,
      institution: 'Kerala Bank',
      lastDigits: '6789',
    );
    final loan = await LoanRepository(db).add(
      LoanTerms(
        lender: 'Example Loan',
        kind: LoanKind.other,
        icon: 'bank',
        principal: 15000000,
        openingBalance: 15000000,
        startDate: DateTime(2026, 5),
        snapshotDate: DateTime(2026, 5),
        rate: 0,
        months: 24,
        emi: 625000,
        paidBefore: 0,
        firstDue: DateTime(2026, 6, 14),
        day: 14,
        currency: 'INR',
        digits: 2,
      ),
      account,
    );
    final compiler = const RuleCompiler();
    final parser = BankSmsParser(
      compiler.loadRuntime(
        jsonDecode(
          await File(
            'packages/universal_bank_sms_parser/distribution/packs/india/kerala.json',
          ).readAsString(),
        ) as Map<String, dynamic>,
      ),
    );
    BankSms message(String suffix) => BankSms(
      sender: 'VM-KELBNK-S',
      body:
          'Dear Customer Your A/c no XXXX$suffix is credited with 6100.00 on 14-07-2026 by Loan Recovery From : 123456789. Balance is -123456.70 - Kerala Bank',
      receivedAt: DateTime(2026, 7, 14),
    );
    final repo = SmsImportRepository(db);
    final a = message('1234'), b = message('2468');
    await repo.enqueue(a, parser.parse(a));
    await repo.enqueue(b, parser.parse(b));
    final first = (await repo.pending()).singleWhere(
      (x) => x.loanAccountLast4 == '1234',
    );
    final suggestions = AgentSuggestionRepository(db);
    await expectLater(
      suggestions.prepareSmsCorrection(smsId: first.id, direction: 'credit'),
      throwsArgumentError,
    );
    final draft = await suggestions.prepareSmsCorrection(
      smsId: first.id,
      accountId: account,
      loanId: loan,
      sameLayout: true,
    );
    await suggestions.add([draft]);
    expect(
      (await repo.pending()).every((x) => x.assignedLoanId == null),
      isTrue,
    );
    final suggestion = (await suggestions.load()).single;
    expect(await suggestions.apply(suggestion.id), isNull);
    final pending = await repo.pending();
    expect(
      pending.singleWhere((x) => x.loanAccountLast4 == '1234').assignedLoanId,
      loan,
    );
    expect(
      pending.singleWhere((x) => x.loanAccountLast4 == '2468').assignedLoanId,
      isNull,
    );
    expect(await TransactionRepository(db).load(), isEmpty);
    expect((await LoanRepository(db).load()).single.events, isEmpty);
  });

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

  testWidgets('loan recovery teaching maps repayment without recording money', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory(), false);
    addTearDown(() => tester.runAsync(db.close));
    late int accountId, loanId;
    final message = BankSms(
      sender: 'VM-KELBNK-S',
      body: 'Dear Customer Your A/c no XXXX1234 is credited with 6100.00 on 14-07-2026 by Loan Recovery From : 123456789. Balance is -123456.70 - Kerala Bank',
      receivedAt: DateTime(2026, 7, 14),
    );
    await tester.runAsync(() async {
      accountId = await AccountRepository(db).save(
        name: 'Example Current',
        currency: 'INR',
        digits: 2,
        openingBalance: 10000000,
        type: AccountType.bank,
        institution: 'Kerala Bank',
        lastDigits: '6789',
      );
      loanId = await LoanRepository(db).add(
        LoanTerms(
          lender: 'Example Loan',
          kind: LoanKind.other,
          icon: 'bank',
          principal: 15000000,
          openingBalance: 15000000,
          startDate: DateTime(2026, 5),
          snapshotDate: DateTime(2026, 5),
          rate: 0,
          months: 24,
          emi: 625000,
          paidBefore: 0,
          firstDue: DateTime(2026, 6, 14),
          day: 14,
          currency: 'INR',
          digits: 2,
        ),
        accountId,
      );
    });
    int? taught;
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.dark, style: AppStyle.simple),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => taught = await showTeachSmsSheet(
                context,
                database: db,
                message: message,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Loan repayment'), findsOneWidget);
    expect(find.text('Money in'), findsNothing);
    await tester.tap(find.byKey(const Key('teach-recovery-loan')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Example Loan'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('teach-recovery-account')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Example Current'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Teach repayment'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await tester.pumpAndSettle();
    expect(taught, 1);
    final key =
        keralaLoanRecoveryMetadata(
              message.body,
              message.sender,
            )!['loanRecoveryRuleKey']
            as String;
    final saved = await tester.runAsync(
      () => SmsCorrectionRepository(db).find('KELBNK', key),
    );
    expect(saved?.loanId, loanId);
    final loan = (await tester.runAsync(() => LoanRepository(db).load()))!
        .single;
    expect(loan.events, isEmpty);
  });
}
