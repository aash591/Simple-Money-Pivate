import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/agent/agent_suggestion_repository.dart';
import 'package:simple_money/data/agent/agent_tools.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/ui/more/ai/ai_suggestions_screen.dart';
import 'package:simple_money/ui/more/ai/structured_suggestion_preview.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  final fixtures =
      <
        (
          AgentSuggestionKind,
          Map<String, Object?>,
          String,
          List<String>,
          String,
        )
      >[
        (
          AgentSuggestionKind.newCategory,
          {'type': 'expense', 'name': 'Broadband', 'icon': 'wifi'},
          'New expense category',
          ['Work expenses > Broadband'],
          'Create category',
        ),
        (
          AgentSuggestionKind.smsCorrection,
          {'accountId': 1},
          '₹390 spent · Demo shop · 25 Dec',
          ['Account: Unassigned → Demo bank', 'Category: Personal → Groceries'],
          'Review bank message',
        ),
        (
          AgentSuggestionKind.smsCorrection,
          {'dismiss': true},
          '₹390 received · Demo alert · 25 Dec',
          ['Dismiss: not a transaction'],
          'Dismiss bank message',
        ),
        (
          AgentSuggestionKind.statementLayout,
          {'fileName': 'December statement-long filename.csv'},
          'Statement layout',
          [
            'Date: Date column',
            'Debit: Money out',
            'Reads 12 of 12 sample rows',
          ],
          'Statement layout',
        ),
        (
          AgentSuggestionKind.debtEntry,
          {
            'kind': 'lend',
            'personName': 'Demo person with a long name',
            'amount': 250000,
            'currency': 'INR',
            'digits': 2,
            'date': '2026-12-25',
          },
          'Lent to Demo person',
          ['Only tracked here. Balance stays the same.', 'Due 5 Jan 2027'],
          'Lend money',
        ),
        (
          AgentSuggestionKind.developerFeedback,
          {
            'kind': 'bug',
            'title': 'Example',
            'message': 'Synthetic feedback, not sent.',
          },
          'Feedback',
          ['Example'],
          'Send developer feedback',
        ),
      ];
  for (final (kind, payload, summary, detail, heading) in fixtures) {
    testWidgets('Review $heading at narrow width and large text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final s = AgentSuggestion(
        id: 1,
        batchId: 'test',
        kind: kind,
        target: 'demo',
        payload: payload,
        before: null,
        summary: summary,
        detail: detail,
        reason: null,
        status: AgentSuggestionStatus.pending,
        error: null,
        createdAt: DateTime(2026, 12, 25),
        decidedAt: null,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.dark, style: AppStyle.aurora),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 740),
              textScaler: TextScaler.linear(1.3),
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                child: StructuredSuggestionPreview(suggestion: s),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(heading), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (kind == AgentSuggestionKind.developerFeedback) {
        expect(
          find.textContaining('Synthetic feedback, not sent.'),
          findsOneWidget,
        );
      }
    });
  }
  testWidgets(
    'Cross-currency transfer preview and approval preserve destination and received amount',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory(), false);
      late int from, into;
      await tester.runAsync(() async {
        from = await AccountRepository(db).save(
          name: 'Demo INR',
          currency: 'INR',
          digits: 2,
          openingBalance: 1000000,
        );
        into = await AccountRepository(
          db,
        ).save(name: 'Demo USD', currency: 'USD', digits: 2, openingBalance: 0);
        final result = await AgentTools(db).call('suggest_transactions', {
          'items': [
            {
              'type': 'transfer',
              'account_id': from,
              'to_account_id': into,
              'amount': '8500',
              'received_amount': '100',
              'date': '2026-12-25',
              'note': 'Demo transfer',
            },
          ],
        });
        expect(result['isError'], isNot(true));
      });
      Future<void> settle() async {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.light),
          home: AiSuggestionsScreen(database: db),
        ),
      );
      await settle();
      expect(find.text('Add transfer'), findsOneWidget);
      expect(find.text('Transfer to Demo USD'), findsOneWidget);
      expect(find.textContaining('Demo USD receives'), findsOneWidget);
      expect(find.textContaining('Demo transfer'), findsOneWidget);
      final approve = find.text('Approve');
      await tester.ensureVisible(approve);
      await tester.tap(approve);
      await settle();
      await tester.runAsync(() async {
        final tx = (await TransactionRepository(db).load()).single;
        expect(tx.toAccountId, into);
        expect(tx.receivedMinor, 10000);
        expect(tx.amountMinor, 850000);
      });
      await tester.tap(find.text('Applied'));
      await settle();
      expect(find.text('Transfer to Demo USD'), findsOneWidget);
      expect(find.text('Transaction recorded'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(db.close);
    },
  );
}
