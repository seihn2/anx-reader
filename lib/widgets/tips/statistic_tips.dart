import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/widgets/common/shelf_design.dart';
import 'package:flutter/material.dart';

class StatisticsTips extends StatelessWidget {
  const StatisticsTips({super.key, this.action});
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return ShelfEmpty(
        icon: Icons.bar_chart_rounded,
        title: l10n.statisticsTips_1,
        description: l10n.statisticsTips_2,
        action: action);
  }
}
