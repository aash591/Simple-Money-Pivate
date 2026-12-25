import 'package:flutter/material.dart';

import '../../../state/debt_store.dart';
import '../../components/feature_page.dart';
import '../../components/menu_list.dart';
import 'cash_counter_screen.dart';
import 'currency_converter_screen.dart';
import 'loan_calculator_screen.dart';
import 'salary_calculator_screen.dart';
import 'savings_planner_screen.dart';
import 'shopping_calculator_screen.dart';
import 'split_bill_screen.dart';
import 'trip_calculator_screen.dart';

/// The calculators live together here, keeping the More screen uncluttered.
class ToolsScreen extends StatelessWidget {
  const ToolsScreen({super.key, this.debtStore});

  final DebtStore? debtStore;

  @override
  Widget build(BuildContext context) {
    Widget row(IconData icon, String title, String purpose, Widget page) =>
        MenuRow(
          icon: icon,
          title: title,
          subtitle: purpose,
          onTap: () => Navigator.of(context).push(FeatureRoute<void>(page)),
        );
    return FeaturePage(
      title: 'Tools',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        children: [
          MenuGroup(
            label: 'Everyday',
            children: [
              row(
                Icons.groups_rounded,
                'Split bill',
                'How much each person owes',
                SplitBillScreen(debtStore: debtStore),
              ),
              row(
                Icons.savings_outlined,
                'Cash counter',
                'Count notes and coins',
                const CashCounterScreen(),
              ),
              row(
                Icons.currency_exchange_rounded,
                'Currency converter',
                'Convert money between currencies',
                const CurrencyConverterScreen(),
              ),
              row(
                Icons.local_gas_station_rounded,
                'Trip cost',
                'Estimate fuel and travel costs',
                const TripCalculatorScreen(),
              ),
            ],
          ),
          const SizedBox(height: 24),
          MenuGroup(
            label: 'Shopping',
            children: [
              row(
                Icons.receipt_long_rounded,
                'Discount calculator',
                'Find the final sale price',
                const DiscountCalculatorScreen(),
              ),
              row(
                Icons.compare_arrows_rounded,
                'Compare unit prices',
                'Find which pack is better value',
                const UnitPriceCalculatorScreen(),
              ),
            ],
          ),
          const SizedBox(height: 24),
          MenuGroup(
            label: 'Loans',
            children: [
              row(
                Icons.table_chart_rounded,
                'EMI calculator',
                'Find the monthly loan payment',
                const LoanCalculatorScreen(),
              ),
              row(
                Icons.price_check_rounded,
                'Loan prepayment',
                'See savings from paying extra',
                const LoanPrepaymentScreen(),
              ),
            ],
          ),
          const SizedBox(height: 24),
          MenuGroup(
            label: 'Savings & income',
            children: [
              row(
                Icons.calendar_month_rounded,
                'Save by a date',
                'How much do I need to save?',
                const SavingsPlannerScreen(),
              ),
              row(
                Icons.flag_rounded,
                'Savings timeline',
                'When will I reach my goal?',
                const SavingsTimelineScreen(),
              ),
              row(
                Icons.access_time_rounded,
                'Work time to afford',
                'How many hours of work is it?',
                const WorkTimeToAffordScreen(),
              ),
              row(
                Icons.payments_rounded,
                'Salary calculator',
                'Hourly, monthly and annual pay',
                const SalaryCalculatorScreen(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
