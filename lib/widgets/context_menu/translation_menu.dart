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
  late final List<LangListEnum> _targets = Prefs().selectionTargets;
  late LangListEnum _active = _targets.first;
  final _results = <LangListEnum, Widget>{};
  Timer? _debounceTimer;
  final _scroll = ScrollController();
  bool _showOriginal = false;

  @override
  void initState() {
    super.initState();
    _request();
  }

  @override
  void didUpdateWidget(TranslationMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.content != widget.content ||
        oldWidget.contextText != widget.contextText) {
      _results.clear();
      _showOriginal = false;
      _request();
    }
  }

  void _request() {
    _debounceTimer?.cancel();
    if (_results.containsKey(_active)) return;
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      final contextText = widget.contextText?.trim();
      setState(() {
        _results[_active] = KeyedSubtree(
          key: UniqueKey(),
          child: Prefs().translateService.provider.translate(
                widget.content,
                Prefs().translateFrom,
                _active,
                contextText: contextText == null || contextText.isEmpty
                    ? null
                    : contextText,
              ),
        );
      });
    });
  }

  void _select(LangListEnum language,
      {bool from = false, bool add = false, bool remove = false}) {
    setState(() {
      if (from) {
        if (language == Prefs().translateFrom) return;
        Prefs().translateFrom = language;
        _results.clear();
      } else {
        if (remove) {
          if (_targets.length < 2) return;
          _targets.remove(language);
          if (language == _active) _active = _targets.first;
        } else {
          if (!_targets.contains(language)) {
            if (add) {
              _targets.add(language);
            } else {
              _targets[_targets.indexOf(_active)] = language;
            }
          }
          _active = language;
        }
        Prefs().selectionTargets = _targets;
        _results.removeWhere((lang, _) => !_targets.contains(lang));
      }
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _request();
    });
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Widget _langPicker(bool from, {bool add = false}) {
    final current = from ? Prefs().translateFrom : _active;
    final anchor = MenuAnchor(
      style: const MenuStyle(
        maximumSize: WidgetStatePropertyAll(Size(300, 330)),
      ),
      menuChildren: [
        for (final lang in <LangListEnum>{
          if (add) ...[
            LangListEnum.japanese,
            LangListEnum.english,
            LangListEnum.simplifiedChinese,
            LangListEnum.french
          ],
          ...LangListEnum.values
        })
          if (from ||
              (lang != LangListEnum.auto && (!add || !_targets.contains(lang))))
            PointerInterceptor(
              child: MenuItemButton(
                onPressed: () => _select(lang, from: from, add: add),
                trailingIcon: (from ? lang == current : _targets.contains(lang))
                    ? const Icon(Icons.check, size: 18)
                    : null,
                child: Text(lang.getNative(context)),
              ),
            ),
      ],
      builder: (context, controller, _) => add
          ? IconButton(
              tooltip: L10n.of(context).addTargetLanguage,
              icon: const Icon(Icons.add_rounded, size: 21),
              color: Theme.of(context).colorScheme.primary,
              visualDensity: VisualDensity.compact,
              onPressed: () =>
                  controller.isOpen ? controller.close() : controller.open(),
            )
          : TextButton(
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
    );
    return add ? anchor : Flexible(child: anchor);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = L10n.of(context);
    final service = Prefs().translateService;
    final isWeb = service.isWebView;
    final long = widget.content.length > 22 || widget.content.contains('\n');
    // Keep visited language results mounted, including streaming AI output.
    final result = Stack(children: [
      for (final item in _results.entries)
        Offstage(
            key: ValueKey(item.key),
            offstage: item.key != _active,
            child: item.value),
      if (!_results.containsKey(_active))
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: LinearProgressIndicator(minHeight: 2),
        )
    ]);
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
                      if (_targets.length < LangListEnum.values.length - 1)
                        _langPicker(false, add: true),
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
                  if (_targets.length > 1)
                    SizedBox(
                      height: 42,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final lang in _targets)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: InputChip(
                                selected: lang == _active,
                                showCheckmark: false,
                                visualDensity: VisualDensity.compact,
                                deleteIcon: const Icon(Icons.close, size: 16),
                                onDeleted: () => _select(lang, remove: true),
                                deleteButtonTooltipMessage: l10n.commonRemove,
                                onPressed: () => _select(lang),
                                label: Text(lang.nativeName, maxLines: 1),
                              ),
                            ),
                        ],
                      ),
                    ),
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
