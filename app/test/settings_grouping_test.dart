import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/rates/exchange_rates.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/state/account_store.dart';
import 'package:simple_money/state/home_layout.dart';
import 'package:simple_money/state/main_currency_controller.dart';
import 'package:simple_money/state/upi_settings.dart';
import 'package:simple_money/ui/components/menu_list.dart';
import 'package:simple_money/ui/more/settings/settings_screen.dart';
import 'package:simple_money/ui/more/home_layout_screen.dart';

void main() {
  Finder group(String label) => find.byWidgetPredicate(
    (widget) => widget is MenuGroup && widget.label == label,
  );

  testWidgets('settings are grouped by purpose, with no lost rows', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory(), false);
    final accounts = AccountStore(AccountRepository(db));
    final client = MockClient((_) async => throw StateError('No network'));
    final currency = MainCurrencyController(
      accounts,
      ExchangeRates(db, client),
    );
    final layout = HomeLayout();
    final upi = UpiSettings(region: 'IN');
    addTearDown(() async {
      currency.dispose();
      accounts.dispose();
      client.close();
      layout.dispose();
      upi.dispose();
      await db.close();
    });
    await tester.pumpWidget(
      MainCurrencyScope(
        controller: currency,
        child: MaterialApp(
          home: SettingsScreen(homeLayout: layout, upiSettings: upi),
        ),
      ),
    );
    await tester.pumpAndSettle();

    const expected = {
      'Appearance': ['Theme', 'Home screen cards'],
      'Money & transactions': [
        'Main currency',
        'Balance adjustments only in history',
        'Google Pay option',
      ],
      'Reminders & feedback': ['Daily reminders', 'Vibrations'],
      'Data & security': ['Sync', 'Your data', 'Security'],
    };
    for (final entry in expected.entries) {
      final section = group(entry.key);
      expect(section, findsOneWidget);
      final rows = find.descendant(of: section, matching: find.byType(MenuRow));
      expect(
        tester.widgetList<MenuRow>(rows).map((row) => row.title).toList(),
        entry.value,
      );
      for (final title in entry.value) {
        expect(find.text(title), findsOneWidget);
      }
    }
    await tester.tap(find.text('Home screen cards'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeLayoutScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('settings without optional controllers remain scrollable', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(360, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Theme'), findsOneWidget);
    expect(find.text('Main currency'), findsNothing);
    expect(find.text('Home screen cards'), findsNothing);
    expect(find.text('Google Pay option'), findsNothing);
    await tester.scrollUntilVisible(find.text('Security'), 160);
    expect(find.text('Security'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
