import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/agent/ai_session.dart';
import 'package:simple_money/data/db/app_database.dart';
import 'package:simple_money/ui/more/ai/ai_assistant_screen.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

class _OfflinePlatform extends AiSessionPlatform {
  @override
  bool get supported => false;
}

class FakeAiSession extends AiSessionController {
  FakeAiSession(AppDatabase db)
    : super(database: db, platform: _OfflinePlatform());
  int starts = 0, stops = 0, codes = 0;
  bool disposed = false;
  ({String code, DateTime expiresAt})? code;
  @override
  String? get relayUrl => 'https://example.invalid';
  @override
  String? get connectorUrl => 'https://example.invalid/mcp';
  @override
  ({String code, DateTime expiresAt})? get pairing => code;
  @override
  Future<void> refreshConnections() async {}
  @override
  Future<void> refreshSuggestions() async {}
  @override
  Future<({String code, DateTime expiresAt})> pairingCode() async {
    codes++;
    code = (
      code: '123456',
      expiresAt: DateTime.now().add(const Duration(minutes: 5)),
    );
    notifyListeners();
    return code!;
  }

  @override
  Future<void> start(Duration length) async {
    starts++;
    endsAt = DateTime.now().add(length);
    status = AiSessionStatus.live;
    notifyListeners();
  }

  @override
  Future<void> stop() async {
    stops++;
    status = AiSessionStatus.off;
    endsAt = null;
    if (!disposed) notifyListeners();
  }

  void connectForTest() {
    code = null;
    connections = [AiConnection('demo', 'ChatGPT', true, DateTime.now())];
    notifyListeners();
  }

  @override
  Future<void> disconnect(AiConnection connection) async {
    connections = connections.where((c) => c.id != connection.id).toList();
    notifyListeners();
  }

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }
}

void main() {
  testWidgets(
    'AI hub guides setup without requesting a code or starting access prematurely',
    (tester) async {
      tester.view
        ..physicalSize = const Size(320, 740)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final db = AppDatabase(NativeDatabase.memory(), false);
      final ai = FakeAiSession(db);
      addTearDown(() async {
        ai.dispose();
        await db.close();
      });
      var suggestionsOpened = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.light, style: AppStyle.simple),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.3)),
            child: child!,
          ),
          home: AiAssistantScreen(
            controller: ai,
            onOpenSuggestions: (_) async {
              suggestionsOpened = true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('AI assistant'), findsOneWidget);
      expect(find.text('Get connection code'), findsNothing);
      expect(find.text('https://example.invalid/mcp'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Review suggestions'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Review suggestions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review suggestions'));
      await tester.pumpAndSettle();
      expect(suggestionsOpened, isTrue);

      Future<void> click(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target.last);
        await tester.pumpAndSettle();
        await tester.tap(target.last);
        await tester.pumpAndSettle();
      }

      await tester.scrollUntilVisible(
        find.text('Connect an AI app'),
        -180,
        scrollable: find.byType(Scrollable).first,
      );
      await click('Connect an AI app');
      expect(find.text('Choose your AI app'), findsOneWidget);
      await click('ChatGPT');
      expect(find.text('Connect ChatGPT'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Copy connection link'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Copy connection link'), findsOneWidget);
      expect(ai.starts, 0);
      expect(ai.codes, 0);
      // Scroll to the second step.
      final code = find.text('Get connection code');
      await tester.scrollUntilVisible(
        code,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(code);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      expect(ai.codes, 1);
      expect(ai.starts, 1);
      expect(find.text('123 456'), findsOneWidget);
      ai.connectForTest();
      await tester.pumpAndSettle();
      await click('Done');
      expect(find.text('AI assistant'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Stop access'),
        -180,
        scrollable: find.byType(Scrollable).first,
      );
      await click('Stop access');
      expect(ai.status, AiSessionStatus.off);
      expect(ai.connections, isNotEmpty);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 1000));
      await tester.pumpAndSettle();

      expect(find.text('Start session'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
