import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/ui/components/app_form_controls.dart';
import 'package:simple_money/ui/components/choice_list_sheet.dart';
import 'package:simple_money/ui/theme/app_theme.dart';

void main() {
  for (final brightness in Brightness.values) {
    for (final style in [AppStyle.simple, AppStyle.glassy, AppStyle.aurora]) {
      testWidgets('shared controls work at large text in $brightness $style', (
        tester,
      ) async {
        tester.view
          ..physicalSize = const Size(320, 740)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        var selected = 'km/L';
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(brightness, style: style),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(1.3)),
              child: child!,
            ),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(24),
                child: StatefulBuilder(
                  builder: (context, setState) => Column(
                    children: [
                      appFormField(
                        context,
                        controller: controller,
                        decoration: const InputDecoration(
                          labelText: 'Distance',
                          hintText: '0',
                          suffixText: 'km',
                        ),
                        keyboardType: TextInputType.number,
                      ),
                      const SizedBox(height: 16),
                      AppChoiceField<String>(
                        label: 'Mileage unit',
                        value: selected,
                        items: const [
                          ChoiceItem(
                            value: 'km/L',
                            label: 'km/L',
                            icon: Icon(Icons.speed_rounded),
                          ),
                          ChoiceItem(
                            value: 'US MPG',
                            label: 'US MPG',
                            icon: Icon(Icons.speed_rounded),
                          ),
                        ],
                        onChanged: (value) => setState(() => selected = value),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.style!.fontSize, greaterThanOrEqualTo(18));
        expect(field.decoration!.filled, isTrue);
        await tester.enterText(find.byType(TextField), '120');
        await tester.pumpAndSettle();
        final choice = find.byType(AppChoiceField<String>);
        await tester.tap(choice);
        await tester.pumpAndSettle();
        expect(find.text('US MPG'), findsOneWidget);
        await tester.tap(find.text('US MPG'));
        await tester.pumpAndSettle();
        expect(selected, 'US MPG');
        expect(controller.text, '120');
        await tester.tap(choice);
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(selected, 'US MPG');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
