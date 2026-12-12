import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/enums/lang_list.dart';
import 'package:anx_reader/service/translate/index.dart';
import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:flutter/material.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

import 'dart:async';

class TranslationMenu extends StatefulWidget {
  const TranslationMenu({
    super.key,
    required this.content,
    required this.expanded,
    required this.onExpand,
    required this.onClose,
    this.contextText,
  });
  final String content;
  final bool expanded;
  final VoidCallback onExpand;
  final VoidCallback onClose;
  final String? contextText;

  @override
  State<TranslationMenu> createState() => _TranslationMenuState();
}

class _TranslationMenuState extends State<TranslationMenu> {
  Widget? _translationWidget;
  Timer? _debounceTimer;
  final _scroll = ScrollController();
  bool _showOriginal = false;

  @override
  void initState() {
    super.initState();
    _request();
  }

  void _request() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      final contextText = widget.contextText;
      setState(() {
        _translationWidget = KeyedSubtree(
          key: UniqueKey(),
          child: translateText(
            widget.content,
            contextText: contextText == null || contextText.trim().isEmpty
                ? null
                : contextText,
          ),
        );
      });
    });
  }

  void _changeLanguage(bool from, LangListEnum language) {
    if ((from ? Prefs().translateFrom : Prefs().translateTo) == language) {
      return;
    }
    if (from) {
      Prefs().translateFrom = language;
    } else {
      Prefs().translateTo = language;
    }
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _translationWidget = null);
    _request();
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Widget _langPicker(bool from) {
    final current = from ? Prefs().translateFrom : Prefs().translateTo;
    return Flexible(
      child: MenuAnchor(
        style: const MenuStyle(
          maximumSize: WidgetStatePropertyAll(Size(300, 330)),
        ),
        menuChildren: [
          for (final lang in LangListEnum.values)
            if (from || lang != LangListEnum.auto)
              PointerInterceptor(
                child: MenuItemButton(
                  onPressed: () => _changeLanguage(from, lang),
                  trailingIcon: lang == current
                      ? const Icon(Icons.check, size: 18)
                      : null,
                  child: Text(lang.getNative(context)),
                ),
              ),
        ],
        builder: (context, controller, _) => TextButton(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            minimumSize: const Size(0, 40),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () =>
              controller.isOpen ? controller.close() : controller.open(),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  current.getNative(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Icon(Icons.expand_more, size: 15),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = L10n.of(context);
    final service = Prefs().translateService;
    final isWeb = service.isWebView;
    final long = widget.content.length > 22 || widget.content.contains('\n');
    final result = _translationWidget ??
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: LinearProgressIndicator(minHeight: 2),
        );
    return Expanded(
      child: SizedBox(
        height: widget.expanded
            ? double.infinity
            : service == TranslateService.ai || isWeb
                ? 500
                : 270,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 290;
            final header = Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      _langPicker(true),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 16,
                        color: colors.onSurfaceVariant,
                      ),
                      _langPicker(false),
                    ],
                  ),
                ),
                IconButton(
                  iconSize: 21,
                  visualDensity: VisualDensity.compact,
                  tooltip: widget.expanded
                      ? l10n.aiHintCollapse
                      : l10n.readingPageFullScreen,
                  onPressed: widget.onExpand,
                  icon: Icon(
                    widget.expanded
                        ? Icons.fullscreen_exit_rounded
                        : Icons.fullscreen_rounded,
                  ),
                ),
                IconButton(
                  iconSize: 19,
                  visualDensity: VisualDensity.compact,
                  tooltip: l10n.close,
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            );
            return Padding(
              padding: EdgeInsets.fromLTRB(
                compact ? 6 : 12,
                1,
                compact ? 4 : 8,
                0,
              ),
              child: Column(
                children: [
                  SizedBox(height: 44, child: header),
                  Expanded(
                    child: isWeb
                        ? result
                        : Scrollbar(
                            controller: _scroll,
                            child: SingleChildScrollView(
                              key: const ValueKey('selection-result'),
                              controller: _scroll,
                              padding: const EdgeInsets.fromLTRB(5, 2, 9, 14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (long || widget.expanded) ...[
                                    InkWell(
                                      onTap: long
                                          ? () => setState(
                                                () => _showOriginal =
                                                    !_showOriginal,
                                              )
                                          : null,
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              widget.content,
                                              maxLines:
                                                  _showOriginal ? null : 1,
                                              overflow: _showOriginal
                                                  ? TextOverflow.visible
                                                  : TextOverflow.ellipsis,
                                              style: theme.textTheme.bodyMedium
                                                  ?.copyWith(
                                                height: 1.45,
                                                color: colors.onSurfaceVariant,
                                              ),
                                            ),
                                          ),
                                          if (long)
                                            Icon(
                                              _showOriginal
                                                  ? Icons.keyboard_arrow_up
                                                  : Icons.keyboard_arrow_down,
                                              size: 18,
                                              color: colors.onSurfaceVariant,
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                  ],
                                  DefaultTextStyle.merge(
                                    style: TextStyle(
                                      fontSize: 16,
                                      height: 1.55,
                                      color: colors.onSurface,
                                    ),
                                    child: result,
                                  ),
                                ],
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
