import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/domain/account.dart';
import 'package:simple_money/domain/loan.dart';
import 'package:simple_money/ui/more/ai/loan_suggestion_card.dart';
import 'package:simple_money/ui/more/ai/recurring_suggestion_card.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  const account = Account(
    id: 1,
    name: 'An account with a long display name',
    currency: 'INR',
    digits: 2,
    balanceMinor: 10000000,
    icon: 'wallet',
  );

  Future<void> show(WidgetTester tester, Widget content) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: content,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'payment histories build only preview rows and open a lazy page',
    (tester) async {
      final built = <int>{};
      await show(
        tester,
        SuggestionHistoryPreview(
          title: 'Past payments',
          pageTitle: 'Payment history',
          name: 'Demo subscriptions',
          summary: '500 saved',
          detail: 'Long histories remain easy to review.',
          itemCount: 500,
          itemBuilder: (context, index) {
            built.add(index);
            return ListTile(title: Text('Sample payment $index'));
          },
        ),
      );
      expect(built, {0, 1, 2});
      await tester.ensureVisible(find.text('Show all 500'));
      await tester.tap(find.text('Show all 500'));
      await tester.pumpAndSettle();
      expect(find.text('Payment history'), findsOneWidget);
      expect(built.length, greaterThan(3));
      expect(built.length, lessThan(100));
      expect(tester.takeException(), isNull);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Show all 500'), findsOneWidget);
    },
  );

  testWidgets(
    'loan net-zero movements show unchanged balance and loan-only scope',
    (tester) async {
      final terms = LoanTerms(
        lender: 'Example Finance',
        kind: LoanKind.personal,
        icon: 'wallet',
        principal: 10000,
        openingBalance: 10000,
        rate: 0,
        months: 1,
        emi: 10000,
        paidBefore: 0,
        firstDue: DateTime(2026, 8, 1),
        day: 1,
        currency: 'INR',
        digits: 2,
      );
      await show(
        tester,
        LoanSuggestionPreview(
          payload: {
            'terms': terms.toJson(),
            'accountId': account.id,
            'receivedIn': account.id,
            'payments': [
              {
                'date': '2026-08-01',
                'amount': 10000,
                'interest': 0,
                'fee': 0,
                'offLedger': false,
              },
            ],
          },
          pending: true,
          accountOf: (id) => id == account.id ? account : null,
          rowFor: (_) => null,
          onUpdatesBalance: (_) {},
        ),
      );
      expect(find.text('Stays the same'), findsOneWidget);
      expect(find.text('Count missing payments as expenses'), findsOneWidget);
      expect(find.textContaining('only appear in this loan'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'recurring review groups SMS impact and never uses raw minor units',
    (tester) async {
      const missingAccountAmount = 123456;
      final payload = <String, Object?>{
        'name': 'Long streaming service name',
        'amount': 99900,
        'cycle': 'monthly',
        'incoming': false,
        'nextDue': '2026-12-01',
        'accountId': account.id,
        'history': [101, 102],
        'smsHistory': [
          {
            'kind': 'unparsed',
            'accountId': account.id,
            'amount': 29900,
            'date': '2026-11-01',
          },
          {
            'kind': 'review',
            'accountId': account.id,
            'amount': 20000,
            'date': '2026-10-01',
          },
          {
            'kind': 'review',
            'accountId': 2,
            'amount': missingAccountAmount,
            'date': '2026-09-01',
          },
        ],
      };
      await show(
        tester,
        RecurringSuggestionPreview(
          payload: payload,
          account: account,
          category: null,
          accountOf: (id) => id == account.id ? account : null,
          rowFor: (id) => Text('Saved payment $id'),
        ),
      );
      expect(find.text('Account changes on approval'), findsOneWidget);
      expect(find.text('- ₹499'), findsOneWidget);
      expect(find.text('Amount unavailable'), findsWidgets);
      expect(find.textContaining('$missingAccountAmount'), findsNothing);
      expect(find.text('2 saved · 3 from SMS'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
