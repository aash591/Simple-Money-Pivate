import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/ui/components/desktop_back_shortcut.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void setPlatform(TargetPlatform platform) {
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
  }

  Widget app(GlobalKey<NavigatorState> key, Widget home) => MaterialApp(
    navigatorKey: key,
    builder: (context, child) =>
        DesktopBackShortcut(navigatorKey: key, child: child!),
    home: home,
  );

  Future<void> escape(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  }

  testWidgets('Escape goes dialog, bottom sheet, page, then stops at root', (
    tester,
  ) async {
    setPlatform(TargetPlatform.windows);
    final key = GlobalKey<NavigatorState>();
    var rootRequests = 0;
    await tester.pumpWidget(
      app(
        key,
        PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) rootRequests++;
          },
          child: const Scaffold(body: Text('Home root')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    key.currentState!.push<void>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (sheetContext) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: sheetContext,
                    builder: (_) =>
                        const AlertDialog(title: Text('Top dialog')),
                  ),
                  child: const Text('Open dialog'),
                ),
              ),
              child: const Text('Open sheet'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open sheet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open dialog'));
    await tester.pumpAndSettle();
    expect(find.text('Top dialog'), findsOneWidget);

    await escape(tester);
    expect(find.text('Top dialog'), findsNothing);
    expect(find.text('Open dialog'), findsOneWidget);
    await escape(tester);
    expect(find.text('Open dialog'), findsNothing);
    expect(find.text('Open sheet'), findsOneWidget);
    await escape(tester);
    expect(find.text('Home root'), findsOneWidget);
    expect(rootRequests, 0);
    await escape(tester);
    expect(find.text('Home root'), findsOneWidget);
    expect(rootRequests, 1);
    expect(key.currentState!.canPop(), isFalse);
  });

  testWidgets('Escape respects focused search and guarded draft confirmation', (
    tester,
  ) async {
    setPlatform(TargetPlatform.windows);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(app(key, const Scaffold(body: Text('Home root'))));
    await tester.pumpAndSettle();
    var searching = true;
    var backRequests = 0;
    key.currentState!.push<void>(
      MaterialPageRoute(
        builder: (context) => StatefulBuilder(
          builder: (context, setState) => PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) async {
              if (didPop) return;
              backRequests++;
              if (searching) {
                setState(() => searching = false);
                return;
              }
              final discard = await showDialog<bool>(
                context: context,
                builder: (dialog) => AlertDialog(
                  title: const Text('Discard draft?'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialog, false),
                      child: const Text('Keep draft'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(dialog, true),
                      child: const Text('Discard'),
                    ),
                  ],
                ),
              );
              if (discard == true && context.mounted) Navigator.pop(context);
            },
            child: Scaffold(
              body: searching
                  ? const TextField(
                      autofocus: true,
                      decoration: InputDecoration(hintText: 'Search'),
                    )
                  : const Text('Draft editor'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'sample');
    await escape(tester);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Draft editor'), findsOneWidget);
    expect(backRequests, 1);
    await escape(tester);
    expect(find.text('Discard draft?'), findsOneWidget);
    // First Escape dismisses the confirmation only. The draft is untouched.
    await escape(tester);
    expect(find.text('Discard draft?'), findsNothing);
    expect(find.text('Draft editor'), findsOneWidget);
    expect(backRequests, 2);
    await escape(tester);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Home root'), findsOneWidget);
    await escape(tester);
    expect(find.text('Home root'), findsOneWidget);
  });

  testWidgets('local popup Escape binding wins over global route shortcut', (
    tester,
  ) async {
    setPlatform(TargetPlatform.windows);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(app(key, const Scaffold(body: Text('Home root'))));
    await tester.pumpAndSettle();
    var calls = 0;
    key.currentState!.push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          body: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () => calls++,
            },
            child: const Focus(autofocus: true, child: Text('Local popup')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await escape(tester);
    expect(calls, 1);
    expect(find.text('Local popup'), findsOneWidget);
  });

  testWidgets('Android native does not install the desktop route shortcut', (
    tester,
  ) async {
    setPlatform(TargetPlatform.android);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(app(key, const Scaffold(body: Text('Home root'))));
    await tester.pumpAndSettle();
    key.currentState!.push<void>(
      MaterialPageRoute(
        builder: (_) => const Scaffold(body: Text('Native page')),
      ),
    );
    await tester.pumpAndSettle();
    await escape(tester);
    if (!kIsWeb) expect(find.text('Native page'), findsOneWidget);
  });
}
