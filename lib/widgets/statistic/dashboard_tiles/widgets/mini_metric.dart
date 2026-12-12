import 'package:flutter/material.dart';

class DashboardMiniMetric extends StatelessWidget {
  const DashboardMiniMetric({
    super.key,
    required this.value,
    required this.label,
    required this.icon,
  });

  final int value;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(children: [
            Icon(icon, size: 17, color: theme.colorScheme.primary),
            const SizedBox(width: 5),
            Text(label, style: theme.textTheme.labelMedium),
          ])),
      const SizedBox(height: 6),
      Expanded(
          child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.topStart,
              child: Text(value.toString(),
                  style: theme.textTheme.headlineMedium
                      ?.copyWith(fontWeight: FontWeight.w700, height: 1.15)))),
    ]);
  }
}
