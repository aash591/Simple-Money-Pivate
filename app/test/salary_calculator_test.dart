import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/domain/salary_calculator.dart';
import 'package:simple_money/ui/more/tools/salary_calculator_screen.dart';

void main() {
  test(
    'work pay rate supports daily and international pay periods exactly',
    () {
      WorkPayRate? rate(
        SalaryBasis basis,
        int pay, {
        int? days = 500,
        int? hours = 800,
        int? weeks = 5200,
      }) => WorkPayRate.calculate(
        pay: pay,
        basis: basis,
        daysPerWeek: days,
        hoursPerDay: hours,
        weeksPerYear: weeks,
      );
      for (final entry in {
        SalaryBasis.hourly: 5000,
        SalaryBasis.daily: 40000,
        SalaryBasis.weekly: 200000,
        SalaryBasis.fortnightly: 400000,
        SalaryBasis.fourWeekly: 800000,
        SalaryBasis.annual: 10400000,
      }.entries) {
        final r = rate(entry.key, entry.value)!;
        expect(r.hourlyMinor, 5000, reason: entry.key.name);
        expect(r.minutesFor(100000), 1200, reason: entry.key.name);
      }
      final monthly = rate(SalaryBasis.monthly, 3000000)!;
      final semi = rate(SalaryBasis.twiceMonthly, 1500000)!;
      expect(monthly.hourlyMinor, 17308);
      expect(monthly.minutesFor(600000), 2080);
      expect(monthly.minutesFor(500000), 1734);
      expect(semi.minutesFor(600000), monthly.minutesFor(600000));
      final sixDays = rate(SalaryBasis.monthly, 3000000, days: 600)!;
      expect(sixDays.minutesFor(600000), 2496);
      expect(
        rate(
          SalaryBasis.hourly,
          5000,
          days: null,
          hours: null,
          weeks: null,
        )!.minutesFor(100000),
        1200,
      );
      expect(
        rate(
          SalaryBasis.daily,
          40000,
          days: null,
          weeks: null,
        )!.minutesFor(100000),
        1200,
      );
      expect(rate(SalaryBasis.monthly, 0), isNull);
      expect(rate(SalaryBasis.monthly, 3000000, days: 0), isNull);
      expect(rate(SalaryBasis.monthly, 3000000, hours: 2401), isNull);
      // A sub-minor-unit rate is still precisely calculable and never divided by a rounded zero.
      expect(rate(SalaryBasis.daily, 1, hours: 800)!.minutesFor(1), 480);
    },
  );

  test('salary conversion uses the same pay periods', () {
    SalaryEstimate result(SalaryBasis basis, int pay) =>
        SalaryEstimate.calculate(
          pay: pay,
          basis: basis,
          daysPerWeek: 500,
          hoursPerDay: 800,
          weeksPerYear: 5200,
        )!;
    expect(result(SalaryBasis.daily, 40000).annual, 10400000);
    expect(result(SalaryBasis.fortnightly, 400000).annual, 10400000);
    expect(result(SalaryBasis.fourWeekly, 800000).annual, 10400000);
    expect(result(SalaryBasis.twiceMonthly, 1500000).annual, 36000000);
  });

  test('annual, weekly, monthly and hourly regular gross all agree', () {
    SalaryEstimate? calculate(int pay, SalaryBasis basis) =>
        SalaryEstimate.calculate(
          pay: pay,
          basis: basis,
          daysPerWeek: 500,
          hoursPerDay: 800,
          weeksPerYear: 5200,
        );
    final annual = calculate(5200000, SalaryBasis.annual)!;
    expect(
      [
        annual.hourly,
        annual.daily,
        annual.weekly,
        annual.monthly,
        annual.annual,
      ],
      [2500, 20000, 100000, 433333, 5200000],
    );
    expect(calculate(100000, SalaryBasis.weekly)!.annual, annual.annual);
    expect(calculate(2500, SalaryBasis.hourly)!.annual, annual.annual);
    expect(calculate(500000, SalaryBasis.monthly)!.annual, 6000000);
  });

  test('overtime, deductions and a fractional schedule use exact ratios', () {
    final result = SalaryEstimate.calculate(
      pay: 10000,
      basis: SalaryBasis.hourly,
      daysPerWeek: 500,
      hoursPerDay: 800,
      weeksPerYear: 5200,
      overtimeHoursPerWeek: 200,
      overtimeMultiplier: 150,
      monthlyDeductions: 200000,
    )!;
    expect(
      [
        result.annual,
        result.overtimeAnnual,
        result.grossAnnual,
        result.netAnnual,
        result.netMonthly,
      ],
      [20800000, 1560000, 22360000, 19960000, 1663333],
    );
    expect(
      SalaryEstimate.calculate(
        pay: 6,
        basis: SalaryBasis.annual,
        daysPerWeek: 550,
        hoursPerDay: 750,
        weeksPerYear: 5050,
      )!.monthly,
      1,
    );
    expect(salaryQuantity('5.5'), 550);
  });

  test('invalid schedule and negative deductions fail validation', () {
    expect(
      SalaryEstimate.calculate(
        pay: 100,
        basis: SalaryBasis.hourly,
        daysPerWeek: 0,
        hoursPerDay: 800,
        weeksPerYear: 5200,
      ),
      isNull,
    );
    expect(
      SalaryEstimate.calculate(
        pay: 100,
        basis: SalaryBasis.hourly,
        daysPerWeek: 700,
        hoursPerDay: 2400,
        weeksPerYear: 5200,
        overtimeHoursPerWeek: 100,
      ),
      isNull,
    );
    expect(salaryQuantity('1.234'), isNull);
    expect(
      SalaryEstimate.calculate(
        pay: 100,
        basis: SalaryBasis.hourly,
        daysPerWeek: 500,
        hoursPerDay: 800,
        weeksPerYear: 5200,
        monthlyDeductions: -1,
      ),
      isNull,
    );
  });

  testWidgets(
    'salary screen displays regular and adjusted pay on narrow display',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(home: SalaryCalculatorScreen()),
      );
      await tester.enterText(find.byKey(const ValueKey('salary-pay')), '50000');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Regular gross pay'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('₹6,00,000'), findsOneWidget);
      expect(find.byKey(const ValueKey('salary-deductions')), findsNothing);
      final expand = find.text('Add overtime or deductions');
      await tester.scrollUntilVisible(
        expand,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(expand);
      await tester.pumpAndSettle();
      await tester.tap(expand);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('salary-deductions')),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        find.byKey(const ValueKey('salary-deductions')),
        '2000',
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Monthly take-home estimate'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('₹48,000'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
