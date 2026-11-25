import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/ui/components/empty_art.dart';

void main() {
  testWidgets('preview', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorSchemeSeed: const Color(0xff7c4dff),
          brightness: Brightness.dark,
        ),
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: Container(
              color: const Color(0xff1c1530),
              padding: const EdgeInsets.all(30),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EmptyArtwork(EmptyArt.handshake, size: 220),
                  SizedBox(width: 30),
                  EmptyArtwork(EmptyArt.handshake, size: 60),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      final img =
          await (key.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 2);
      final b = await img.toByteData(format: ui.ImageByteFormat.png);
      File(
        'C:/Users/ADMIN/AppData/Local/Temp/claude/4e2970bbf4310bc2/58b36035-c1fa-46f0-9fce-709cd79d8a7e/scratchpad/hs.png',
      ).writeAsBytesSync(b!.buffer.asUint8List());
    });
  });
}
