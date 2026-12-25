import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:simple_money/domain/loan.dart';
import 'package:simple_money/ui/components/accent_glow.dart';
import 'package:simple_money/ui/components/animated_amount.dart';
import 'package:simple_money/ui/components/common.dart';
import 'package:simple_money/ui/components/money_amount_text.dart';
import 'package:simple_money/ui/components/money_text.dart';
import 'package:simple_money/ui/components/private_amount.dart';
import 'package:simple_money/ui/components/transactions/transaction_row.dart';
import 'package:simple_money/ui/more/loans/loan_progress_card.dart';
import 'package:simple_money/ui/theme/app_theme.dart';
import 'package:simple_money/ui/theme/app_typography.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('shared currency and compact loan chart visual preview', (
    tester,
  ) async {
    final boundary = GlobalKey();
    final report = <String, Object>{};
    final loans = [
      for (var i = 0; i < 3; i++)
        Loan(
          id: i + 1,
          accountId: 1,
          terms: LoanTerms(
            lender: 'Demo loan',
            kind: LoanKind.personal,
            icon: 'bank',
            principal: 8000000,
            openingBalance: 5200000,
            rate: 12,
            months: 60,
            emi: loanEmi(8000000, 12, 60),
            paidBefore: 0,
            firstDue: DateTime(2026, 1, 31),
            day: 31,
            currency: 'INR',
            digits: 2,
          ),
        ),
    ];
    Future<void> shot(String name) async {
      final box =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 1.5);
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      report[name] = base64Encode(data.buffer.asUint8List());
      image.dispose();
    }

    for (final (style, brightness) in [
      (AppStyle.simple, Brightness.light),
      (AppStyle.aurora, Brightness.dark),
    ]) {
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            key: ValueKey(style),
            debugShowCheckedModeBanner: false,
            theme: appTheme(brightness, style: style),
            home: Scaffold(
              body: AccentGlowScope(
                child: SafeArea(
                  child: ListView(
                    padding: const EdgeInsets.all(18),
                    children: [
                      MoneyCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Demo balance'),
                            const SizedBox(height: 8),
                            Builder(
                              builder: (context) => MoneyText(
                                '\u20b984,977.62',
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 12),
                            const MoneyAmountText(
                              'SAR 12,340.75',
                              style: AppTypography.rowAmount,
                            ),
                            const MoneyAmountText(
                              r'-$10.20',
                              style: AppTypography.rowAmount,
                            ),
                            const SizedBox(height: 8),
                            PrivateAmount(
                              label: 'Demo total',
                              child: AnimatedAmount(
                                value: 8497762,
                                format: (_) => '\u20b984,977.62',
                                style: AppTypography.heroAmount,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      LoanProgressCard(loans: loans),
                      const SizedBox(height: 16),
                      const MoneyCard(
                        padding: EdgeInsets.zero,
                        child: TransactionRow(
                          icon: Icon(Icons.shopping_bag_outlined),
                          title: 'Demo purchase',
                          subtitle: 'Shopping',
                          amount: '-\u20b91,234.56',
                          amountColor: Colors.red,
                          stamp: '10:15 AM',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 850));
      await tester.pumpAndSettle();
      expect(find.text('35% repaid'), findsOneWidget);
      report['${style.name}_loan_height'] = tester
          .getSize(find.byType(LoanProgressCard))
          .height;
      await tester.tap(find.byTooltip('Show demo total'));
      await tester.pumpAndSettle();
      await shot(style.name);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
    binding.reportData = report;
  });
}
