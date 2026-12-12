import 'dart:math' as math;

import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/page/reading_page.dart';
import 'package:anx_reader/widgets/context_menu/excerpt_menu.dart';
import 'package:anx_reader/widgets/context_menu/reader_note_menu.dart';
import 'package:anx_reader/widgets/context_menu/search_menu.dart';
import 'package:anx_reader/widgets/context_menu/translation_menu.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

import 'package:anx_reader/dao/book_note.dart';
import 'package:anx_reader/models/book_note.dart';

Future<void> showContextMenu(
  BuildContext context,
  double left,
  double top,
  double right,
  double bottom,
  String annoContent,
  String annoCfi,
  int? annoId,
  bool footnote,
  Axis axis, {
  String? contextText,
}) async {
  final playerKey = epubPlayerKey.currentState;
  if (playerKey == null) return;
  bool isNewNote = false;

  if (Prefs().autoMarkSelection && annoId == null) {
    // Auto-highlight logic
    final String type = Prefs().annotationType;
    final String color = Prefs().annotationColor;

    final BookNote bookNote = BookNote(
      bookId: playerKey.book.id,
      content: annoContent,
      cfi: annoCfi,
      chapter: playerKey.chapterTitle,
      type: type,
      color: color,
      createTime: DateTime.now(),
      updateTime: DateTime.now(),
    );

    final id = await bookNoteDao.save(bookNote);
    bookNote.setId(id);
    playerKey.addAnnotation(bookNote);
    annoId = id;
    isNewNote = true;
  }

  if (!context.mounted || !playerKey.mounted) return;
  final renderBox =
      epubPlayerKey.currentContext?.findRenderObject() as RenderBox?;
  final renderBoxSize = renderBox?.size;

  final mediaQuery = MediaQuery.of(context);
  final double screenHeight = renderBoxSize?.height ?? mediaQuery.size.height;
  final double screenWidth = renderBoxSize?.width ?? mediaQuery.size.width;
  final Offset localToGlobal =
      renderBox?.localToGlobal(Offset.zero) ?? Offset.zero;

  final viewportRect = Rect.fromLTWH(
    localToGlobal.dx,
    localToGlobal.dy,
    screenWidth,
    screenHeight,
  );

  final selectionRect = Rect.fromLTRB(
    localToGlobal.dx + left * screenWidth,
    localToGlobal.dy + top * screenHeight,
    localToGlobal.dx + right * screenWidth,
    localToGlobal.dy + bottom * screenHeight,
  );

  playerKey.removeOverlay();

  void onClose() {
    playerKey.webViewController.execute('clearSelection()');
    playerKey.removeOverlay();
    playerKey.restoreReaderFocus();
  }

  playerKey.contextMenuEntry = OverlayEntry(
    builder: (context) {
      final card = _ContextMenuOverlay(
        axis: axis,
        selectionRect: selectionRect,
        viewportRect: viewportRect,
        annoContent: annoContent,
        annoCfi: annoCfi,
        annoId: annoId,
        footnote: footnote,
        contextText: contextText,
        onClose: onClose,
        showTranslationDefault: !isNewNote && Prefs().autoTranslateSelection,
      );
      // The book can be in night mode independently of the app.
      final background = int.tryParse(
        playerKey.backgroundColor ?? '',
        radix: 16,
      );
      if (background == null ||
          Prefs().eInkMode ||
          Theme.of(context).brightness == Brightness.dark ||
          ThemeData.estimateBrightnessForColor(Color(background)) !=
              Brightness.dark) {
        return card;
      }
      return Theme(
        data: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: Prefs().themeColor,
            brightness: Brightness.dark,
            surfaceContainer: const Color(0xFF23212B),
          ),
        ),
        child: card,
      );
    },
  );

  Overlay.of(context).insert(playerKey.contextMenuEntry!);
}

// One layout pass measures the actual toolbar and keeps it inside the reader.
// The expanded result uses the same subtree so a stream never restarts on resize.
class SelectionLayout extends SingleChildLayoutDelegate {
  const SelectionLayout({
    required this.bounds,
    required this.selection,
    required this.axis,
    required this.expanded,
    required this.showResult,
    required this.footnote,
  });

  final Rect bounds;
  final Rect selection;
  final Axis axis;
  final bool expanded;
  final bool showResult;
  final bool footnote;
  static const double gap = 10;
  // Android draws its native text selection handles below the range.
  double get lowerGap =>
      axis == Axis.horizontal && defaultTargetPlatform == TargetPlatform.android
          ? 36
          : gap;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.min(bounds.width, expanded ? 720.0 : 500.0);
    final openSide = math.max(
      selection.top - bounds.top - gap,
      bounds.bottom - selection.bottom - lowerGap,
    );
    final limit = math.min(bounds.height, footnote ? 380.0 : 620.0);
    final naturalHeight = axis == Axis.horizontal
        ? openSide.clamp(math.min(240.0, limit), limit).toDouble()
        : limit;
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: expanded || !showResult ? bounds.height : naturalHeight,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    if (expanded) return bounds.center - childSize.center(Offset.zero);
    final horizontal = axis == Axis.horizontal;
    double place(
      double start,
      double end,
      double min,
      double max,
      double extent,
      bool anchored,
    ) {
      final before = start - min - gap;
      final after = max - end - lowerGap;
      final preferred = !anchored
          ? (start + end - extent) / 2
          : after >= extent || after >= before
              ? end + lowerGap
              : start - extent - gap;
      return preferred.clamp(min, math.max(min, max - extent));
    }

    return Offset(
      place(
        selection.left,
        selection.right,
        bounds.left,
        bounds.right,
        childSize.width,
        !horizontal,
      ),
      place(
        selection.top,
        selection.bottom,
        bounds.top,
        bounds.bottom,
        childSize.height,
        horizontal,
      ),
    );
  }

  @override
  bool shouldRelayout(SelectionLayout oldDelegate) =>
      bounds != oldDelegate.bounds ||
      selection != oldDelegate.selection ||
      axis != oldDelegate.axis ||
      expanded != oldDelegate.expanded ||
      showResult != oldDelegate.showResult ||
      footnote != oldDelegate.footnote;
}

class _ContextMenuOverlay extends StatefulWidget {
  const _ContextMenuOverlay({
    required this.axis,
    required this.selectionRect,
    required this.viewportRect,
    required this.annoContent,
    required this.annoCfi,
    required this.annoId,
    required this.footnote,
    this.contextText,
    required this.onClose,
    required this.showTranslationDefault,
  });

  final Axis axis;
  final Rect selectionRect;
  final Rect viewportRect;
  final String annoContent;
  final String annoCfi;
  final int? annoId;
  final bool footnote;
  final String? contextText;
  final VoidCallback onClose;
  final bool showTranslationDefault;

  @override
  State<_ContextMenuOverlay> createState() => _ContextMenuOverlayState();
}

class _ContextMenuOverlayState extends State<_ContextMenuOverlay> {
  final _noteKey = GlobalKey<ReaderNoteMenuState>();
  late bool _translate = widget.showTranslationDefault;
  late int? _noteId = widget.annoId;
  bool _note = false;
  bool _noteCreated = false;
  bool _search = false;
  bool _expanded = false;
  bool _detached = false;

  void _toggleExpanded() {
    if (!_detached && defaultTargetPlatform == TargetPlatform.android) {
      // Native handles float above Flutter, including above an expanded card.
      // The selected text, CFI and context already belong to this overlay.
      final player = epubPlayerKey.currentState;
      player?.setSelectionClearLocked(true);
      player?.webViewController.execute('clearSelection()');
      _detached = true;
    }
    setState(() => _expanded = !_expanded);
  }

  String _query = '';

  @override
  void dispose() {
    epubPlayerKey.currentState?.setSelectionClearLocked(false);
    super.dispose();
  }

  void _show({
    bool note = false,
    bool search = false,
    bool translate = false,
    String? query,
  }) {
    if (!mounted) return;
    setState(() {
      _expanded = false;
      _translate = translate;
      _note = note;
      _noteCreated = _noteCreated || note;
      _search = search;
      if (query != null) _query = query;
    });
    epubPlayerKey.currentState?.setSelectionClearLocked(
      _detached || note || search,
    );
  }

  Future<void> _openNote(int id) async {
    if (!mounted) return;
    _noteId = id;
    _show(note: true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) await _noteKey.currentState?.showNoteDialog(id);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final colors = Theme.of(context).colorScheme;
    final eink = Prefs().eInkMode;
    final safe = Rect.fromLTRB(
      media.padding.left,
      media.padding.top,
      media.size.width - media.padding.right,
      media.size.height -
          math.max(media.padding.bottom, media.viewInsets.bottom),
    );
    final available = safe.intersect(widget.viewportRect);
    if (available.width < 60 || available.height < 72) {
      return const SizedBox.shrink();
    }
    final bounds = available.deflate(available.height < 120 ? 2 : 10);
    final decoration = BoxDecoration(
      color: eink ? Colors.white : colors.surfaceContainer,
      borderRadius: BorderRadius.circular(eink ? 8 : 20),
      border: Border.all(
        color:
            eink ? Colors.black : colors.outlineVariant.withValues(alpha: 0.55),
      ),
      boxShadow: [
        if (!eink)
          const BoxShadow(
            color: Color(0x260D0929),
            blurRadius: 24,
            offset: Offset(0, 6),
          ),
      ],
    );
    final result = _translate || _search || _note;
    return Positioned.fill(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_detached)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onClose,
            ),
          CustomSingleChildLayout(
            key: const ValueKey('selection-layout'),
            delegate: SelectionLayout(
              bounds: bounds,
              selection: widget.selectionRect,
              axis: widget.axis,
              expanded: _expanded,
              showResult: result,
              footnote: widget.footnote,
            ),
            child: PointerInterceptor(
              child: DecoratedBox(
                decoration: decoration,
                child: Material(
                  color: Colors.transparent,
                  borderRadius: decoration.borderRadius as BorderRadius,
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Offstage(
                        offstage: _expanded || (result && bounds.height < 175),
                        child: ExcerptMenu(
                          annoCfi: widget.annoCfi,
                          annoContent: widget.annoContent,
                          contextText: widget.contextText,
                          id: widget.annoId,
                          onClose: widget.onClose,
                          footnote: widget.footnote,
                          translating: _translate,
                          toggleTranslationMenu: () =>
                              _show(translate: !_translate),
                          toggleReaderNoteMenu: ({show}) =>
                              _show(note: show ?? !_note),
                          toggleSearchMenu: ({show, query}) =>
                              _show(search: show ?? !_search, query: query),
                          openReaderNoteMenu: _openNote,
                          onNoteCreated: (id) {
                            if (mounted) setState(() => _noteId = id);
                          },
                        ),
                      ),
                      if (result && !_expanded && bounds.height >= 175)
                        const Divider(height: 1),
                      if (_translate)
                        Flexible(
                          key: const ValueKey('translation'),
                          child: Row(
                            children: [
                              TranslationMenu(
                                content: widget.annoContent,
                                contextText: widget.contextText,
                                expanded: _expanded,
                                onExpand: _toggleExpanded,
                                onClose: widget.onClose,
                              ),
                            ],
                          ),
                        ),
                      if (_noteCreated)
                        Flexible(
                          flex: _note ? 1 : 0,
                          child: Offstage(
                            offstage: !_note,
                            child: Row(
                              children: [
                                ReaderNoteMenu(
                                  key: _noteKey,
                                  noteId: _noteId,
                                  decoration: const BoxDecoration(),
                                  axis: Axis.horizontal,
                                  onVisibilityChange: (show) {
                                    if (mounted && _note && !show) {
                                      _show(note: show);
                                    }
                                  },
                                  onSizeChanged: () {},
                                  onSaved: widget.onClose,
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (_search)
                        Flexible(
                          child: Row(
                            children: [
                              SearchMenu(
                                query: _query,
                                decoration: const BoxDecoration(),
                                axis: Axis.horizontal,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
