import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/ui/components/account_balance_card.dart';
import 'package:simple_money/ui/components/private_amount.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  testWidgets('folded account balances and eye stay beside selector arrows', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    double fold = 1;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.dark),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: AccountBalanceCard(
                  account: null,
                  title: 'All accounts',
                  detail: 'Total balance',
                  balance: -7914777,
                  format: (_) => '-₹79,147.77',
                  balanceLabel: 'Total balance',
                  currency: 'INR',
                  fold: fold,
                  onSelect: () {},
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final chevron = find.byIcon(Icons.unfold_more_rounded);
    final hidden = find.byIcon(Icons.visibility_outlined);
    final shown = find.byIcon(Icons.visibility_off_outlined);
    double gap(Finder eye) =>
        tester.getTopLeft(chevron).dx - tester.getTopRight(eye).dx;
    expect(gap(hidden), inInclusiveRange(0, 15));
    await tester.tap(find.byTooltip('Show total balance'));
    await tester.pumpAndSettle();
    expect(gap(shown), inInclusiveRange(0, 15));
    final amountRight = tester.getTopRight(shown).dx;
    await tester.tap(find.byTooltip('Hide total balance'));
    await tester.pumpAndSettle();
    expect(tester.getTopRight(hidden).dx, closeTo(amountRight, 1));
    // The amount smoothly moves from the left in expanded mode to the right
    // in folded mode, while the existing shared summary layout stays intact.
    update(() => fold = .75);
    await tester.pumpAndSettle();
    final intermediate = tester.getTopRight(hidden).dx;
    update(() => fold = 0);
    await tester.pumpAndSettle();
    expect(tester.getTopRight(hidden).dx, lessThan(intermediate));
    expect(
      tester.widget<PrivateAmount>(find.byType(PrivateAmount)).alignment,
      Alignment.centerLeft,
    );
    expect(tester.takeException(), isNull);
  });
}
