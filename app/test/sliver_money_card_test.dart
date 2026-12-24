import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/state/appearance_controller.dart';
import 'package:simple_money/ui/components/common.dart';
import 'package:simple_money/ui/components/transactions/sliver_money_card.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  for (final style in AppStyle.values) {
    testWidgets('lazy day card matches ordinary card: ${style.name}', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(360, 640)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final boundary = GlobalKey();
      Widget row(int i) =>
          SizedBox(height: 48, child: Center(child: Text('Transaction $i')));
      Future<Uint8List> shoot(bool lazy, double offset) async {
        final controller = ScrollController(initialScrollOffset: offset);
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              key: ValueKey((lazy, offset)),
              theme: appTheme(Brightness.dark, style: style),
              home: Scaffold(
                body: CustomScrollView(
                  controller: controller,
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
                      sliver: lazy
                          ? SliverMoneyCard(
                              sliver: SliverList.builder(
                                itemCount: 30,
                                itemBuilder: (context, i) => row(i),
                              ),
                            )
                          : SliverToBoxAdapter(
                              child: MoneyCard(
                                padding: EdgeInsets.zero,
                                child: Column(children: List.generate(30, row)),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final data = await tester.runAsync(() async {
          final render =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await render.toImage();
          final bytes = (await image.toByteData())!.buffer.asUint8List();
          image.dispose();
          return bytes;
        });
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
        return data!;
      }

      for (final offset in [0.0, 430.0, 840.0]) {
        final original = await shoot(false, offset);
        final candidate = await shoot(true, offset);
        var changed = 0;
        var total = 0;
        for (var i = 0; i < original.length; i += 4) {
          var delta = 0;
          for (var c = 0; c < 3; c++) {
            delta += (original[i + c] - candidate[i + c]).abs();
          }
          if (delta > 12) changed++;
          total += delta;
        }
        expect(
          changed / (original.length / 4),
          lessThan(.01),
          reason: 'paint differs at offset $offset',
        );
        expect(total / original.length, lessThan(.5));
        expect(tester.takeException(), isNull);
      }
    });
  }
}
