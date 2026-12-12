import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:flutter/material.dart';

class ShelfHeading extends StatelessWidget {
  const ShelfHeading(this.label, {super.key, this.trailing, this.inset = 20});
  final String label;
  final Widget? trailing;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(inset, 14, inset, 14),
      child: Row(children: [
        Expanded(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                    letterSpacing: -.6,
                    color: colors.onSurface))),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

class ShelfGroup extends StatelessWidget {
  const ShelfGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Material(
        color: colors.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
              color: Prefs().eInkMode
                  ? Colors.black
                  : colors.outlineVariant.withValues(alpha: .65)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (int i = 0; i < children.length; ++i) ...[
            if (i > 0) const Divider(height: 1, indent: 56, endIndent: 16),
            children[i],
          ]
        ]),
      ),
    );
  }
}

class ShelfEmpty extends StatelessWidget {
  const ShelfEmpty(
      {super.key,
      required this.icon,
      required this.title,
      this.description,
      this.action});
  final IconData icon;
  final String title;
  final String? description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(26, 16, 26, 28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 80,
            height: 80,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: .09),
              borderRadius: BorderRadius.circular(25),
            ),
            child: Icon(icon, size: 38, color: colors.primary),
          ),
          const SizedBox(height: 20),
          Text(title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurface)),
          if (description != null) ...[
            const SizedBox(height: 8),
            Text(description!,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 14,
                    height: 1.55,
                    color: colors.onSurfaceVariant)),
          ],
          if (action != null) ...[const SizedBox(height: 22), action!],
        ]),
      ),
    );
  }
}
