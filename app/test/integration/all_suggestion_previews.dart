import 'dart:convert';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:simple_money/data/agent/agent_suggestion_repository.dart';
import 'package:simple_money/data/agent/agent_tools.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/data/repositories/account_repository.dart';
import 'package:simple_money/data/repositories/category_repository.dart';
import 'package:simple_money/data/repositories/transaction_repository.dart';
import 'package:simple_money/domain/category.dart';
import 'package:simple_money/domain/transaction.dart';
import 'package:simple_money/ui/more/ai/ai_suggestions_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('All MCP review cards render on Android with synthetic data', (
    tester,
  ) async {
    final report = <String, Object>{};
    for (final kind in [
      'category',
      'debt',
      'transfer',
      'transaction_edit',
      'recurring',
      'account',
      'portfolio',
      'loan',
      'sms',
      'rule',
      'statement',
      'feedback',
    ]) {
      final db = AppDatabase(NativeDatabase.memory(), false);
      final tools = AgentTools(db);
      final bank = await AccountRepository(db).save(
        name: 'Demo Bank',
        currency: 'INR',
        digits: 2,
        openingBalance: 5000000,
        lastDigits: '1234',
      );
      final usd = await AccountRepository(db).save(
        name: 'Demo USD Wallet',
        currency: 'USD',
        digits: 2,
        openingBalance: 0,
      );
      final second = await AccountRepository(db).save(
        name: 'Demo Savings',
        currency: 'INR',
        digits: 2,
        openingBalance: 1000000,
      );
      final cats = await CategoryRepository(db).load();
      final expense = cats.firstWhere((c) => c.type == CategoryType.expense);
      final other = cats.firstWhere(
        (c) => c.type == CategoryType.expense && c.id != expense.id,
      );
      Future<void> call(String tool, Map<String, Object?> args) async {
        final reply = await tools.call(tool, args, client: 'ChatGPT');
        expect(reply['isError'], isNot(true), reason: '$kind $reply');
        expect(
          (await tools.suggestions.load(
            statuses: {AgentSuggestionStatus.pending},
          )).isNotEmpty,
          isTrue,
          reason: '$kind $reply',
        );
      }

      Future<void> draft(
        AgentSuggestionKind type,
        Map<String, Object?> payload,
        String summary,
        List<String> detail,
      ) async {
        await tools.suggestions.add([
          AgentSuggestionDraft(
            kind: type,
            target: 'demo',
            payload: payload,
            summary: summary,
            detail: detail,
          ),
        ]);
      }

      switch (kind) {
        case 'category':
          await tools.suggestions.add([
            await tools.suggestions.prepareNewCategory(
              name: 'Broadband',
              type: CategoryType.expense,
              icon: 'wifi',
            ),
          ]);
        case 'debt':
          await call('suggest_debt_entries', {
            'items': [
              {
                'person': 'Demo person',
                'kind': 'lend',
                'amount': '1500',
                'currency': 'INR',
                'date': '2026-12-25',
                'due_date': '2027-01-10',
                'ignore_matches': true,
              },
            ],
          });
        case 'transfer':
          await call('suggest_transactions', {
            'items': [
              {
                'type': 'transfer',
                'account_id': bank,
                'to_account_id': usd,
                'amount': '8500',
                'received_amount': '100',
                'date': '2026-12-25',
                'note': 'Demo currency exchange',
              },
            ],
          });
        case 'transaction_edit':
          final id = await TransactionRepository(db).addExpenseOrIncome(
            type: TransactionType.expense,
            amountMinor: 125000,
            accountId: bank,
            categoryId: expense.id,
            title: 'Demo utility payment',
            date: DateTime(2026, 12, 20),
          );
          await call('suggest_transaction_edits', {
            'items': [
              {
                'transaction_id': id,
                'category_id': other.id,
                'note': 'Demo corrected note',
              },
            ],
          });
        case 'recurring':
          await call('suggest_recurring_payments', {
            'items': [
              {
                'name': 'Demo rent',
                'amount': '12000',
                'account_id': bank,
                'next_due': '2027-01-01',
              },
            ],
          });
        case 'account':
          await call('suggest_account_changes', {
            'items': [
              {'action': 'merge', 'account_id': second, 'merge_into_id': bank},
            ],
          });
        case 'portfolio':
          await call('suggest_account_changes', {
            'items': [
              {
                'action': 'create',
                'name': 'Demo Broker',
                'place': 'broker',
                'balance': '100000',
              },
            ],
          });
          expect(
            await tools.suggestions.apply(
              (await tools.suggestions.load(limit: 1)).single.id,
            ),
            isNull,
          );
          final broker = (await AccountRepository(
            db,
          ).load()).firstWhere((a) => a.name == 'Demo Broker');
          await call('suggest_portfolio_changes', {
            'items': [
              {
                'action': 'add_holding',
                'account_id': broker.id,
                'kind': 'fund',
                'name': 'Demo Index Fund',
                'symbol': '122639',
                'units': '41.2',
                'price': '75.5',
                'fees': '15',
              },
            ],
          });
        case 'loan':
          await call('suggest_loan', {
            'lender': 'Demo Finance',
            'asset': 'Laptop',
            'amount': '12000',
            'rate': 0,
            'months': 12,
            'emi': '1000',
            'start_date': '2026-09-01',
            'first_due': '2026-10-02',
            'end_date': '2027-09-02',
            'outstanding': '9000',
            'as_of': '2026-12-03',
            'paid_from_last_digits': '1234',
            'payments': [
              for (final m in ['10', '11', '12'])
                {'date': '2026-$m-02', 'amount': '1000'},
            ],
          });
        case 'sms':
          await db.customStatement(
            "INSERT INTO sms_imports (fingerprint, sender, body, received_at, candidate, rule_id, pack_version) VALUES (?, 'DEMO-BANK', ?, ?, ?, 'test', 1)",
            [
              'demo',
              'Rs.390 debited from A/c **1234 at Demo Store',
              DateTime(2026, 12, 24).millisecondsSinceEpoch,
              jsonEncode({
                'amountMinor': 39000,
                'currencyCode': 'INR',
                'direction': 'debit',
                'countryCode': 'IN',
                'bankName': 'Demo Bank',
                'accountLast4': '1234',
                'counterparty': 'Demo Store',
                'isCreditCard': false,
              }),
            ],
          );
          await call('suggest_sms_corrections', {
            'items': [
              {'sms_id': 'demo', 'account_id': bank, 'category_id': expense.id},
            ],
          });
        case 'rule':
          await draft(
            AgentSuggestionKind.parserRule,
            {
              'bankName': 'Demo Bank',
              'senders': ['DEMO-BANK'],
              'samples': ['Rs 259 debited at Demo Store A/c XX1234.'],
            },
            'New SMS rule · Demo Bank',
            [
              'From: DEMO-BANK',
              'Reads: amount, account, payee',
              'Read all 1 sample, e.g. ₹259 debit · Demo Store',
              'Category: Groceries',
              'Sample: Rs 259 debited at Demo Store A/c XX1234.',
            ],
          );
        case 'statement':
          await draft(
            AgentSuggestionKind.statementLayout,
            {'fileName': 'Demo statement.csv'},
            'Statement layout · Demo statement.csv',
            [
              'Date: Transaction date',
              'Description: Narration',
              'Debit: Money out',
              'Credit: Money in',
              'Reads 12 of 12 sample rows, e.g. 2026-12-25 · 199.00 debit · Demo Store',
            ],
          );
        case 'feedback':
          await tools.suggestions.add([
            tools.suggestions.prepareDeveloperFeedback(
              message: 'Example only. Improve the review screen for very long transaction descriptions.',
              title: 'Review layout',
              kind: 'feature_request',
            ),
          ]);
      }
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(Brightness.dark, style: AppStyle.aurora),
            home: AiSuggestionsScreen(database: db),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 850));
      await tester.pumpAndSettle();
      expect(find.text('Pending 1'), findsOneWidget, reason: kind);
      expect(tester.takeException(), isNull, reason: kind);
      Future<void> shot(String name) async {
        final box =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await box.toImage(pixelRatio: 1.5);
        final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        report[name] = base64Encode(data.buffer.asUint8List());
        image.dispose();
      }

      await shot(kind);
      final list = find.byType(CustomScrollView).first;
      final scrollable = find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(
        find.text('Approve'),
        300,
        scrollable: scrollable,
        maxScrolls: 12,
      );
      await tester.pumpAndSettle();
      expect(find.text('Approve'), findsOneWidget, reason: kind);
      expect(tester.takeException(), isNull, reason: kind);
      if (kind == 'loan' || kind == 'rule') await shot('${kind}_footer');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await db.close();
    }
    binding.reportData = report;
  });
}
