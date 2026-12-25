import 'dart:convert';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:simple_money/data/db/app_database.dart';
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

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('Debt history image on Android and native document chooser', (
    tester,
  ) async {
    final report = <String, Object>{};
    final db = AppDatabase(NativeDatabase.memory(), false);
    final accounts = AccountStore(AccountRepository(db));
    final cats = CategoryStore(CategoryRepository(db));
    final transactions = TransactionStore(TransactionRepository(db), accounts);
    final store = DebtStore(
      DebtRepository(db),
      accountStore: accounts,
      categoryStore: cats,
      transactionStore: transactions,
    );
    await accounts.load();
    await cats.load();
    await transactions.load();
    final id = await store.addEntry(
      newPersonName: 'Demo Person',
      newPersonPhone: '+910000000000',
      kind: DebtKind.borrow,
      amountMinor: 1000000,
      currency: 'INR',
      digits: 2,
      date: DateTime(2026, 11, 26),
      note: 'Short-term loan',
    );
    await store.addEntry(
      personId: id,
      kind: DebtKind.repay,
      amountMinor: 500000,
      currency: 'INR',
      digits: 2,
      date: DateTime(2026, 12, 2),
      note: 'Partial repayment',
    );
    await store.load();
    final person = store.personById(id)!;
    final short = await renderDebtHistoryImage(
      person,
      entries: person.entries,
      asOf: DateTime(2026, 12, 25),
    );
    report['statement_short'] = base64Encode(short.png);
    report['statement_pdf'] = base64Encode(
      await renderDebtHistoryPdf(
        person,
        entries: person.entries,
        asOf: DateTime(2026, 12, 25),
      ),
    );
    final entries = [
      for (var i = 20; i >= 1; i--)
        DebtEntry(
          id: i,
          personId: 1,
          kind: i.isEven ? DebtKind.repay : DebtKind.borrow,
          amountMinor: i.isEven ? 35000 : 125000,
          currency: 'INR',
          digits: 2,
          date: DateTime(2026, 12, i),
          note: i % 5 == 0 ? 'Example partial repayment' : null,
        ),
    ];
    final long = await renderDebtHistoryImage(
      PersonDebts(const DebtPerson(id: 1, name: 'Demo Person'), entries),
      entries: entries,
      asOf: DateTime(2026, 12, 25),
    );
    expect(long.height, greaterThan(short.height * 2));
    report['statement_long'] = base64Encode(long.png);
    final boundary = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(Brightness.dark, style: AppStyle.aurora),
          home: PersonDebtsScreen(store: store, personId: id),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final share = find.byTooltip('Share debt history');
    await tester.scrollUntilVisible(
      share,
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final box =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await box.toImage(pixelRatio: 1.5);
    final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    report['history_screen'] = base64Encode(data.buffer.asUint8List());
    image.dispose();
    expect(share, findsOneWidget);
    await tester.tap(share);
    await tester.pumpAndSettle();
    expect(find.text('PNG image'), findsOneWidget);
    expect(find.text('PDF document'), findsOneWidget);
    await tester.tap(find.text('PDF document'));
    await tester.pump(const Duration(milliseconds: 100));
    await Future<void>.delayed(const Duration(seconds: 2));
    print('DEBT_SHARE_PDF_CHOOSER_READY');
    // Host checks the Android chooser and dismisses with Back, never selects a recipient.
    await Future<void>.delayed(const Duration(seconds: 18));
    await tester.pumpAndSettle();
    await tester.tap(share);
    await tester.pumpAndSettle();
    await tester.tap(find.text('PNG image'));
    await tester.pump(const Duration(milliseconds: 100));
    await Future<void>.delayed(const Duration(seconds: 2));
    print('DEBT_SHARE_PNG_CHOOSER_READY');
    await Future<void>.delayed(const Duration(seconds: 18));
    await tester.pumpAndSettle();
    expect(store.personById(id)!.entries.length, 2);
    expect(store.personById(id)!.balances.single.amountMinor, -500000);
    expect(tester.takeException(), isNull);
    binding.reportData = report;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    store.dispose();
    accounts.dispose();
    cats.dispose();
    transactions.dispose();
    await db.close();
  });
}
