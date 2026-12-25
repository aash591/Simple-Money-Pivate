import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/ui/components/row_reveal.dart';
import 'package:simple_money/ui/components/row_transition.dart';
import 'package:simple_money/ui/transactions/transaction_widgets.dart';

void main() {
  testWidgets('Optional row changes height smoothly and reverses in place', (
    tester,
  ) async {
    var show = true;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return Column(
                children: [
                  RowReveal(
                    child: show
                        ? const SizedBox(
                            key: Key('reveal-child'),
                            height: 100,
                            child: Text('Account'),
                          )
                        : null,
                  ),
                  const Text('Next row'),
                ],
              );
            },
          ),
        ),
      ),
    );
    final reveal = find.byType(RowReveal);
    final next = find.text('Next row');
    final open = tester.getTopLeft(next).dy;
    expect(tester.hasRunningAnimations, isFalse);
    update(() => show = false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final partial = tester.getTopLeft(next).dy;
    expect(partial, inExclusiveRange(open - 100, open));
    final hidden = find.descendant(
      of: reveal,
      matching: find.byType(IgnorePointer),
    );
    expect(tester.widget<IgnorePointer>(hidden).ignoring, isTrue);
    update(() => show = true);
    await tester.pump();
    expect(tester.getTopLeft(next).dy, closeTo(partial, .01));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(next).dy, closeTo(open, .01));
    update(() => show = false);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reveal-child')), findsNothing);
    expect(tester.getTopLeft(next).dy, closeTo(open - 100, .01));
    update(() => show = true);
    await tester.pump();
    expect(tester.getTopLeft(next).dy, closeTo(open - 100, .01));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(next).dy, closeTo(open, .01));
  });

  testWidgets('Reduced motion and hidden detail divider are immediate', (
    tester,
  ) async {
    var show = false;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return TransactionDetailsCard(
                  rows: [
                    const Text('Toggle'),
                    TransactionDetailReveal(
                      child: show ? const Text('Paid from') : null,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    expect(find.byType(Divider), findsNothing);
    update(() => show = true);
    await tester.pump();
    expect(find.text('Paid from'), findsOneWidget);
    expect(find.byType(Divider), findsOneWidget);
    expect(
      tester
          .widget<SizeTransition>(find.byType(SizeTransition))
          .sizeFactor
          .value,
      1,
    );
    expect(tester.hasRunningAnimations, isFalse);
    update(() => show = false);
    await tester.pump();
    expect(find.text('Paid from'), findsNothing);
    expect(find.byType(Divider), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('A new transaction reveals only on its initial presentation', (
    tester,
  ) async {
    Widget host(bool entering) => MaterialApp(
      home: Scaffold(
        body: RowTransition(
          entering: entering,
          child: const SizedBox(height: 100, child: Text('Synced')),
        ),
      ),
    );
    await tester.pumpWidget(host(true));
    double factor() => tester
        .widget<SizeTransition>(find.byType(SizeTransition))
        .sizeFactor
        .value;
    expect(factor(), 0);
    await tester.pump(const Duration(milliseconds: 160));
    expect(factor(), inExclusiveRange(0.0, 1.0));
    await tester.pumpAndSettle();
    expect(factor(), 1);
    await tester.pumpWidget(host(false));
    expect(factor(), 1);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
