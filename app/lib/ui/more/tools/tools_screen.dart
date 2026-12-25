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
    Widget row(IconData icon, String title, Widget page) => MenuRow(
      icon: icon,
      title: title,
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
                SplitBillScreen(debtStore: debtStore),
              ),
              row(
                Icons.receipt_long_rounded,
                'Shopping calculator',
                const ShoppingCalculatorScreen(),
              ),
              row(
                Icons.currency_exchange_rounded,
                'Currency converter',
                const CurrencyConverterScreen(),
              ),
              row(
                Icons.local_gas_station_rounded,
                'Trip calculator',
                const TripCalculatorScreen(),
              ),
              row(
                Icons.savings_outlined,
                'Cash counter',
                const CashCounterScreen(),
              ),
            ],
          ),
          const SizedBox(height: 24),
          MenuGroup(
            label: 'Planning',
            children: [
              row(
                Icons.table_chart_rounded,
                'Loan calculator',
                const LoanCalculatorScreen(),
              ),
              row(
                Icons.flag_rounded,
                'Savings planner',
                const SavingsPlannerScreen(),
              ),
              row(
                Icons.payments_rounded,
                'Salary calculator',
                const SalaryCalculatorScreen(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
