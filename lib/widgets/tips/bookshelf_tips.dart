import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/widgets/common/shelf_design.dart';
import 'package:flutter/material.dart';

class BookshelfTips extends StatelessWidget {
  const BookshelfTips({super.key, this.action});
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return ShelfEmpty(
        icon: Icons.auto_stories_outlined,
        title: l10n.bookshelfTips_1,
        description: l10n.bookshelfTips_2,
        action: action);
  }
}
