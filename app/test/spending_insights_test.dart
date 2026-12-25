import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/budget_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/spending_insights_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/currency_scope.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/category_store.dart';
import 'package:simple_money/state/pro_controller.dart';
import 'package:simple_money/state/transaction_store.dart';
import 'package:simple_money/ui/more/insights/spending_insights_screen.dart';
import 'package:simple_money/ui/more/more_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

import 'preview_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late AccountStore accounts;
  late CategoryStore categories;
  late TransactionStore transactions;
  late SpendingInsightsRepository repository;
  late int account, cafe, food, salary, refund, adjustment;
  final today = DateTime(2026, 12, 25, 12);
  const scope = SingleCurrency('INR', 2);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory(), false);
    accounts = AccountStore(AccountRepository(db));
    categories = CategoryStore(CategoryRepository(db));
    transactions = TransactionStore(TransactionRepository(db), accounts);
    repository = SpendingInsightsRepository(db);
    await accounts.load();
    await categories.load();
    await transactions.load();
    await accounts.save(
      name: 'Wallet',
      currency: 'INR',
      digits: 2,
      openingBalance: 2000000,
    );
    account = accounts.accounts.single.id;
    final c = categories.categories.firstWhere((c) => c.name == 'Cafe');
    cafe = c.id;
    food = c.parentId!;
    salary = categories.categories.firstWhere((c) => c.name == 'Salary').id;
    refund = categories.categories.firstWhere((c) => c.name == 'Refunds').id;
    adjustment = await db.customInsert(
      "INSERT INTO categories(name,type,sort_order) VALUES('Balance adjustment','debt_loan',999)",
    );
    ProController.enforceLimits = true;
    ProController.instance.subscribed = false;
  });
  tearDown(() async {
    ProController.instance.subscribed = false;
    ProController.enforceLimits = true;
    accounts.dispose();
    categories.dispose();
    transactions.dispose();
    await db.close();
  });
  var next = 1;
  Future<void> add(
    DateTime date,
    int amount, {
    int? category,
    int? from,
    String type = 'expense',
    String title = 'Cafe',
  }) async {
    await db.customInsert(
      """
      INSERT INTO transactions(id,type,amount_minor,account_id,category_id,title,date,created_at)
      VALUES(?,?,?,?,?,?,?,?)
    """,
      variables: [
        Variable(next++),
        Variable(type),
        Variable(amount),
        Variable(from ?? account),
        Variable(category ?? cafe),
        Variable(title),
        Variable(date.millisecondsSinceEpoch),
        Variable(date.millisecondsSinceEpoch),
      ],
    );
  }

  Future<void> data() async {
    for (final day in [2, 6, 15, 22]) {
      await add(DateTime(2026, 11, day), 10000);
      await add(DateTime(2026, 12, day), 30000);
    }
    await add(DateTime(2026, 12, 10), 20000, category: refund, type: 'income');
    await add(DateTime(2026, 12, 10), 80000, category: adjustment);
    await add(DateTime(2026, 12, 10), 90000, type: 'transfer');
    await add(
      DateTime(2026, 12, 25),
      100000,
    ); // partial today excluded from comparison
    await add(DateTime(2026, 12, 29), 100000); // future excluded from pace
    await BudgetRepository(db).saveTotal(
      currency: 'INR',
      digits: 2,
      fromMonth: DateTime(2026, 12),
      amountMinor: 400000,
    );
  }

  test('equal complete days, December and leap-month boundaries', () {
    final (a, b) = SpendingInsightsRepository.windows(today);
    expect(a.days, 24);
    expect(b.days, 24);
    expect(a.end, DateTime(2026, 12, 25));
    expect(b.end, DateTime(2026, 11, 25));
    final (c, d) = SpendingInsightsRepository.windows(DateTime(2024, 3, 31));
    expect(c.days, 29);
    expect(d.end, DateTime(2024, 3, 1));
    final (e, f) = SpendingInsightsRepository.windows(DateTime(2027, 1, 2));
    expect(e.start, DateTime(2026, 12, 1));
    expect(f.start, DateTime(2026, 11, 1));
    expect(e.days, f.days);
  });
  test(
    'exact recorded gross spending, parent/child, repeats and budget cutoff',
    () async {
      await data();
      final r = await repository.load(scope, asOf: today);
      expect(r.comparable, isTrue);
      expect(r.currentTotal, 120000);
      expect(r.previousTotal, 40000);
      expect(r.trends.single.id, food);
      expect(r.trends.single.current - r.trends.single.previous, 80000);
      expect(r.repeats.single.count, 4);
      expect(r.repeats.single.days, 4);
      expect(r.repeats.single.amount, 120000);
      expect(r.budgets.single.line.spent, 220000);
      expect(r.budgets.single.daysRemaining, 7);
      final matches = await repository.entries(
        scope,
        r.current,
        parentId: food,
      );
      expect(matches.length, 4);
      expect(matches.fold(0, (sum, t) => sum + t.amountMinor), 120000);
      final repeats = await repository.entries(
        scope,
        r.current,
        categoryId: cafe,
        label: 'cafe',
      );
      expect(
        repeats.map((t) => t.id).toSet(),
        matches.map((t) => t.id).toSet(),
      );
    },
  );
  test(
    'no data, no percentage claim; thin previous period remains insufficient',
    () async {
      var r = await repository.load(scope, asOf: today);
      expect(r.comparable, isFalse);
      expect(r.trends, isEmpty);
      expect(r.repeats, isEmpty);
      for (final day in [2, 6, 15, 22])
        await add(DateTime(2026, 12, day), 50000);
      await add(DateTime(2026, 11, 2), 100, type: 'income', category: salary);
      r = await repository.load(scope, asOf: today);
      expect(r.comparable, isFalse);
      expect(r.trends, isEmpty);
      expect(r.repeats.single.count, 4);
    },
  );
  test(
    'archived historical spend remains; missing FX suppresses claims',
    () async {
      await data();
      await accounts.save(
        name: 'USD',
        currency: 'USD',
        digits: 2,
        openingBalance: 10000,
      );
      final usd = accounts.accounts.firstWhere((a) => a.currency == 'USD').id;
      await add(
        DateTime(2026, 12, 15),
        1000,
        from: usd,
        category: refund,
        type: 'income',
      );
      final incomeOnly = await repository.load(
        const CombinedCurrency('INR', 2),
        asOf: today,
      );
      expect(incomeOnly.missing, isEmpty);
      expect(incomeOnly.comparable, isTrue);
      await add(DateTime(2026, 12, 15), 1000, from: usd);
      await db.customUpdate(
        'UPDATE accounts SET archived_at=? WHERE id=?',
        variables: [Variable(today.millisecondsSinceEpoch), Variable(account)],
      );
      final native = await repository.load(scope, asOf: today);
      expect(native.currentTotal, 120000);
      expect(native.comparable, isTrue);
      final missing = await repository.load(
        const CombinedCurrency('INR', 2),
        asOf: today,
      );
      expect(missing.missing, {'USD'});
      expect(missing.comparable, isFalse);
      expect(missing.repeats, isEmpty);
      final combined = await repository.load(
        const CombinedCurrency('INR', 2, rates: {'USD': .01}),
        asOf: today,
      );
      expect(combined.currentTotal, 220000);
      expect(combined.comparable, isTrue);
    },
  );
  test(
    'recurring only active linked outgoing bills; no guessed subscriptions',
    () async {
      Future<void> bill(
        int id,
        String name, {
        int paused = 0,
        int incoming = 0,
        int? linked,
      }) async {
        await db.customInsert(
          """
      INSERT INTO recurring_payments(id,name,amount_minor,currency,digits,cycle,next_due,day,
        account_id,category_id,remind,paused,incoming)
      VALUES(?,?,12000,'INR',2,'monthly','2027-01-02',2,?,?,0,?,?)
      """,
          variables: [
            Variable(id),
            Variable(name),
            Variable(linked),
            Variable(cafe),
            Variable(paused),
            Variable(incoming),
          ],
        );
      }

      await bill(901, 'Active', linked: account);
      await bill(902, 'Paused', linked: account, paused: 1);
      await bill(903, 'Incoming', linked: account, incoming: 1);
      await bill(904, 'Detached');
      final r = await repository.load(scope, asOf: today);
      expect(r.recurring.single.payment.name, 'Active');
      expect(r.recurringMonthly, 12000);
    },
  );

  testWidgets('More entry opens locked insights; no existing chart removed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.dark),
        home: Scaffold(
          body: MoreScreen(
            store: accounts,
            categoryStore: categories,
            transactionStore: transactions,
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.text('Spending insights'));
    await tester.tap(find.text('Spending insights'));
    await tester.pumpAndSettle();
    expect(find.text('Explore Pro'), findsOneWidget);
    expect(find.textContaining('existing charts'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('actual insights narrow and wide, matching entries open', (
    tester,
  ) async {
    await tester.runAsync(data);
    ProController.instance.subscribed = true;
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    if (const bool.fromEnvironment('INSIGHT_PREVIEW'))
      await tester.runAsync(loadPreviewFonts);
    Future<void> open(Size size, Brightness brightness) async {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(brightness),
            home: SpendingInsightsScreen(
              accountStore: accounts,
              categoryStore: categories,
              transactionStore: transactions,
              initialScope: scope,
              now: today,
            ),
          ),
        ),
      );
      for (
        var i = 0;
        i < 20 && find.text('Spending comparison').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.text('Spending comparison'), findsOneWidget);
    }

    await open(const Size(320, 680), Brightness.dark);
    if (const bool.fromEnvironment('INSIGHT_PREVIEW')) {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final img = await boundary.toImage(pixelRatio: 1.5);
        final bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!
            .buffer
            .asUint8List();
        await Directory('build/insight_preview').create(recursive: true);
        await File('build/insight_preview/phone-dark.png').writeAsBytes(bytes);
        img.dispose();
      });
    }

    expect(find.textContaining('More recorded spending'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Category changes'), 150);
    await tester.ensureVisible(
      find.text(categories.categories.firstWhere((c) => c.id == food).name),
    );
    await tester.tap(
      find.text(categories.categories.firstWhere((c) => c.id == food).name),
    );
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(find.textContaining('4 entries'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await open(const Size(1440, 900), Brightness.light);
    expect(tester.takeException(), isNull);
    if (const bool.fromEnvironment('INSIGHT_PREVIEW')) {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final img = await boundary.toImage(pixelRatio: 1);
        final bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!
            .buffer
            .asUint8List();
        await Directory('build/insight_preview').create(recursive: true);
        await File('build/insight_preview/wide-light.png').writeAsBytes(bytes);
        img.dispose();
      });
    }
  });
}
