import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/account.dart';
import 'package:simple_money/domain/transaction.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/components/account_flow_metric.dart';
import 'package:simple_money/ui/components/common.dart';
import 'package:simple_money/ui/more/accounts/account_overview_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  testWidgets(
    'account summary shares compact flow metrics with correct directions',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = AppDatabase(NativeDatabase.memory(), false);
      final accounts = AccountStore(AccountRepository(db));
      final categories = CategoryStore(CategoryRepository(db));
      final transactions = TransactionStore(
        TransactionRepository(db),
        accounts,
      );
      addTearDown(() async {
        accounts.dispose();
        categories.dispose();
        transactions.dispose();
        await db.close();
      });
      await tester.runAsync(() async {
        for (final font in ['Manrope', 'Inter']) {
          final bytes = await File('assets/fonts/$font.ttf').readAsBytes();
          await (FontLoader(
            font,
          )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
        }
        final icons = await File(
          'build/unit_test_assets/fonts/MaterialIcons-Regular.otf',
        ).readAsBytes();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(Future.value(ByteData.sublistView(icons)))).load();
        await accounts.load();
        await categories.load();
        await transactions.load();
        await accounts.save(
          name: 'Cash in hand',
          type: AccountType.cash,
          icon: 'wallet',
          currency: 'INR',
          digits: 2,
          openingBalance: 2000000,
        );
        await transactions.addExpenseOrIncome(
          type: TransactionType.expense,
          amountMinor: 1015000,
          accountId: accounts.accounts.first.id,
          categoryId: categories.categories
              .firstWhere((c) => c.name == 'Cafe')
              .id,
          title: 'Sample purchase',
          date: DateTime.now(),
        );
      });
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(Brightness.dark, style: AppStyle.simple),
            home: AccountOverviewScreen(
              accountId: accounts.accounts.first.id,
              accountStore: accounts,
              categoryStore: categories,
              transactionStore: transactions,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final metrics = find.byType(AccountFlowMetric);
      expect(metrics, findsNWidgets(2));
      final spent = tester.widget<AccountFlowMetric>(metrics.first);
      final received = tester.widget<AccountFlowMetric>(metrics.last);
      expect(spent.label, 'Spent');
      expect(spent.icon, Icons.arrow_upward_rounded);
      expect(received.label, 'Received');
      expect(received.icon, Icons.arrow_downward_rounded);
      expect(received.alignEnd, isTrue);
      final spentCard = find
          .ancestor(of: metrics.first, matching: find.byType(MoneyCard))
          .first;
      final receivedCard = find
          .ancestor(of: metrics.last, matching: find.byType(MoneyCard))
          .first;
      expect(spentCard.evaluate().single, receivedCard.evaluate().single);
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final image =
            await (boundary.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 1.5);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory('build/account-summary-flow').create(recursive: true);
        await File('build/account-summary-flow/summary.png')
            .writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
      tester.view.physicalSize = const Size(320, 800);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
