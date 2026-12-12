import 'package:anx_reader/service/ai/reading_study.dart';
import 'package:anx_reader/widgets/reading_page/reading_study_sheet.dart';
import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/constants/note_annotations.dart';
import 'package:anx_reader/dao/book_note.dart';
import 'package:anx_reader/enums/search_display_mode.dart';
import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/main.dart';
import 'package:anx_reader/models/book_note.dart';
import 'package:anx_reader/page/reading_page.dart';
import 'package:anx_reader/page/settings_page/ai.dart';
import 'package:anx_reader/page/vocabulary_page.dart';
import 'package:anx_reader/service/tts/tts_handler.dart';
import 'package:anx_reader/utils/env_var.dart';
import 'package:anx_reader/utils/toast/common.dart';
import 'package:anx_reader/widgets/book_share/excerpt_share_service.dart';
import 'package:anx_reader/widgets/context_menu/offline_dictionary_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsx_plus/iconsx_plus.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:url_launcher/url_launcher.dart';

class ExcerptMenu extends StatefulWidget {
  final String annoCfi;
  final String annoContent;
  final String? contextText;
  final int? id;
  final Function() onClose;
  final bool footnote;
  final bool translating;
  final VoidCallback toggleTranslationMenu;
  final void Function({bool? show}) toggleReaderNoteMenu;
  final void Function({bool? show, String? query}) toggleSearchMenu;
  final Future<void> Function(int noteId) openReaderNoteMenu;
  final void Function(int noteId) onNoteCreated;

  const ExcerptMenu({
    super.key,
    required this.annoCfi,
    required this.annoContent,
    this.contextText,
    this.id,
    required this.onClose,
    required this.footnote,
    required this.translating,
    required this.toggleTranslationMenu,
    required this.toggleReaderNoteMenu,
    required this.toggleSearchMenu,
    required this.openReaderNoteMenu,
    required this.onNoteCreated,
  });

  @override
  ExcerptMenuState createState() => ExcerptMenuState();
}

class ExcerptMenuState extends State<ExcerptMenu> {
  bool deleteConfirm = false;
  late bool _palette = widget.id != null;
  int? noteId;
  BookNote? _currentNote;
  late String annoType;
  late String annoColor;

  @override
  initState() {
    super.initState();
    annoType = Prefs().annotationType;
    annoColor = Prefs().annotationColor;
    _initializeExistingNote();
  }

  Future<void> _initializeExistingNote() async {
    final existingId = widget.id;
    if (existingId == null) {
      return;
    }

    try {
      final note = await bookNoteDao.selectBookNoteById(existingId);
      if (!mounted) {
        return;
      }
      setState(() {
        _currentNote = note;
        noteId = note.id;
        annoType = note.type;
        annoColor = note.color;
      });
      if (!widget.footnote &&
          note.readerNote != null &&
          note.readerNote!.isNotEmpty) {
        await widget.openReaderNoteMenu(note.id!);
      }
    } catch (_) {
      // When the note cannot be loaded we keep the defaults from Prefs.
    }
  }

  Future<BookNote?> _fetchLatestNote() async {
    final existingId = noteId ?? widget.id;
    if (existingId == null) {
      return null;
    }

    try {
      return await bookNoteDao.selectBookNoteById(existingId);
    } catch (_) {
      return null;
    }
  }

  Future<BookNote> _persistNote({
    String? color,
    String? type,
    String? content,
  }) async {
    final existingNote = await _fetchLatestNote() ?? _currentNote;
    final now = DateTime.now();

    final resolvedContent = (content ?? widget.annoContent).trim().isNotEmpty
        ? (content ?? widget.annoContent)
        : (existingNote?.content ?? widget.annoContent);
    final resolvedType = type ?? existingNote?.type ?? annoType;
    final resolvedColor = color ?? existingNote?.color ?? annoColor;

    final BookNote bookNote = BookNote(
      id: existingNote?.id ?? widget.id,
      bookId:
          existingNote?.bookId ?? epubPlayerKey.currentState!.widget.book.id,
      content: resolvedContent,
      cfi: existingNote?.cfi ?? widget.annoCfi,
      chapter:
          existingNote?.chapter ?? epubPlayerKey.currentState!.chapterTitle,
      type: resolvedType,
      color: resolvedColor,
      readerNote: existingNote?.readerNote,
      createTime: existingNote?.createTime ?? now,
      updateTime: now,
    );

    final id = await bookNoteDao.save(bookNote);
    bookNote.setId(id);
    widget.onNoteCreated(id);

    if (mounted) {
      setState(() {
        _currentNote = bookNote;
        noteId = id;
        annoType = resolvedType;
        annoColor = resolvedColor;
      });
    } else {
      _currentNote = bookNote;
      noteId = id;
      annoType = resolvedType;
      annoColor = resolvedColor;
    }

    return bookNote;
  }

  Icon deleteIcon() {
    return deleteConfirm
        ? const Icon(EvaIcons.close_circle, color: Colors.red)
        : const Icon(Icons.delete);
  }

  void deleteHandler() {
    if (deleteConfirm) {
      final existing = noteId ?? widget.id;
      if (existing != null) {
        bookNoteDao.deleteBookNoteById(existing);
        epubPlayerKey.currentState!.removeAnnotation(widget.annoCfi);
      }
      widget.onClose();
    } else {
      setState(() {
        deleteConfirm = true;
      });
    }
  }

  Future<void> onColorSelected(String color, {bool close = true}) async {
    Prefs().annotationColor = color;
    if (mounted) {
      setState(() {
        annoColor = color;
      });
    } else {
      annoColor = color;
    }
    final bookNote = await _persistNote(color: color);
    epubPlayerKey.currentState!.addAnnotation(bookNote);
    if (close) {
      widget.onClose();
    }
  }

  Future<void> onTypeSelected(String type) async {
    Prefs().annotationType = type;
    if (mounted) {
      setState(() {
        annoType = type;
      });
    } else {
      annoType = type;
    }
    final bookNote = await _persistNote(type: type);
    epubPlayerKey.currentState!.addAnnotation(bookNote);
  }

  Widget iconButton({required Icon icon, required Function() onPressed}) {
    return IconButton(
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 40, height: 42),
      style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
      icon: icon,
      onPressed: onPressed,
    );
  }

  Widget colorButton(String color) {
    return iconButton(
      icon: Icon(Icons.circle, color: Color(int.parse('0x88$color'))),
      onPressed: () {
        onColorSelected(color);
      },
    );
  }

  Widget typeButton(String type, IconData icon) {
    return iconButton(
      icon: Icon(
        icon,
        color: annoType == type ? Color(int.parse('0xff$annoColor')) : null,
      ),
      onPressed: () {
        onTypeSelected(type);
      },
    );
  }

  Future<void> _openAiSkills() async {
    final navigator = Navigator.of(context);
    final l10n = L10n.of(context);
    final passage = widget.annoContent;
    final contextText = widget.contextText;
    final book = epubPlayerKey.currentState?.book;
    final source = book?.title ?? '';
    final prompts = Prefs()
        .userPrompts
        .where((prompt) => prompt.enabled)
        .toList()
      ..sort((a, b) => a.order.compareTo(b.order));

    void openVocabulary(String title, {String? skill}) {
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => VocabularyPickerPage(
            title: title,
            passage: passage,
            contextText: contextText,
            source: source,
            skill: skill,
          ),
        ),
      );
    }

    widget.onClose();
    final action = await showModalBottomSheet<VoidCallback>(
      context: navigator.context,
      isScrollControlled: true,
      constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(navigator.context).height * .8),
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => PointerInterceptor(
        child: SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                leading: const Icon(Icons.menu_book_outlined),
                title: Text(l10n.vocabularyLookup),
                onTap: () => Navigator.pop(
                  sheetContext,
                  () => openVocabulary(l10n.vocabularyLookup),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.find_in_page_outlined),
                title: Text(l10n.contextDictionary),
                onTap: () => Navigator.pop(
                    sheetContext,
                    () => openVocabulary(l10n.contextDictionary,
                        skill:
                            'Explain only the selected item in its actual sentence. Infer its base form, point to the contextual clue, contrast a misleading sense, and include the matching source sentence as the example.')),
              ),
              ListTile(
                leading: const Icon(Icons.link_rounded),
                title: Text(l10n.studyPhrases),
                onTap: () => Navigator.pop(
                    sheetContext,
                    () => openVocabulary(l10n.studyPhrases,
                        skill:
                            'Extract only actual multiword expressions, phrasal verbs, idioms or collocations that occur in the selection or include the selected word in the surrounding sentence. Give their contextual meaning and the source example. Return no unrelated words.')),
              ),
              if (book != null) ...[
                for (final step in [StudyStep.analysis, StudyStep.clue])
                  ListTile(
                    leading: Icon(step == StudyStep.analysis
                        ? Icons.account_tree_outlined
                        : Icons.layers_outlined),
                    title: Text(step == StudyStep.analysis
                        ? l10n.sentenceAnalysis
                        : l10n.progressiveReading),
                    onTap: () => Navigator.pop(
                        sheetContext,
                        () => showReadingStudy(navigator.context,
                            first: step,
                            text: passage,
                            surrounding: contextText,
                            book: book)),
                  ),
                ListTile(
                  leading: const Icon(Icons.bookmarks_outlined),
                  title: Text(l10n.bookMemory),
                  onTap: () => Navigator.pop(sheetContext,
                      () => editBookMemory(navigator.context, book)),
                ),
              ],
              for (final prompt in prompts)
                ListTile(
                  leading: Icon(
                    prompt.vocabularyOutput
                        ? Icons.menu_book_outlined
                        : Icons.auto_awesome_outlined,
                  ),
                  title: Text(prompt.name),
                  onTap: () => Navigator.pop(sheetContext, () {
                    if (prompt.vocabularyOutput) {
                      openVocabulary(prompt.name, skill: prompt.content);
                    } else {
                      readingPageKey.currentState?.showAiChat(
                        content: '${prompt.content}\n\n$passage',
                        sendImmediate: true,
                      );
                    }
                  }),
                ),
              ListTile(
                leading: const Icon(Icons.bookmarks_outlined),
                title: Text(l10n.vocabularyBook),
                onTap: () => Navigator.pop(sheetContext, () {
                  navigator.push(
                    MaterialPageRoute<void>(
                      builder: (_) => const VocabularyPage(),
                    ),
                  );
                }),
              ),
              ListTile(
                leading: const Icon(Icons.tune),
                title: Text(l10n.contextMenuManageAiSkills),
                onTap: () => Navigator.pop(sheetContext, () {
                  navigator.push(
                    MaterialPageRoute<void>(
                      builder: (_) => const AISettings(onlyUserPrompts: true),
                    ),
                  );
                }),
              ),
            ],
          ),
        ),
      ),
    );
    if (navigator.mounted) action?.call();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final colors = Theme.of(context).colorScheme;
    final showLabels = Prefs().showActionLabels;
    final secondary = <_Action>[
      (
        onTap: () async {
          widget.onClose();
          final playerState = epubPlayerKey.currentState;
          if (playerState == null) return;

          // Stop existing TTS playback if any
          await audioHandler.stop();

          // Now initialize TTS - it will use the current (updated) position
          await TtsHandler().init(
            () => playerState.initTts(fromCfi: widget.annoCfi),
            playerState.ttsNext,
            playerState.ttsPrev,
          );

          // Start TTS - audioHandler.play() will call TTS speak
          await audioHandler.play();
        },
        icon: const Icon(Icons.headphones),
        text: L10n.of(context).contextMenuNarrate,
      ),
      if (!widget.footnote)
        (
          onTap: () async {
            epubPlayerKey.currentState?.setSelectionClearLocked(true);
            await onColorSelected(annoColor, close: false);
            final targetId = noteId ?? widget.id;
            if (targetId != null) {
              await widget.openReaderNoteMenu(targetId);
            } else {
              widget.toggleReaderNoteMenu(show: true);
            }
          },
          icon: const Icon(EvaIcons.edit_2_outline),
          text: L10n.of(context).contextMenuWriteIdea,
        ),
      if (EnvVar.enableAIFeature)
        (
          onTap: () {
            widget.onClose();
            final key = readingPageKey.currentState;
            if (key != null) {
              key.showAiChat(content: widget.annoContent, sendImmediate: false);
              key.aiChatKey.currentState?.inputController.text =
                  widget.annoContent;
            }
          },
          icon: const Icon(EvaIcons.message_circle_outline),
          text: L10n.of(context).aiChat,
        ),
      (
        onTap: () {
          final displayMode = Prefs().searchDisplayMode;
          final engine = Prefs().selectedSearchEngine;
          final query = widget.annoContent;

          switch (displayMode) {
            case SearchDisplayMode.popup:
              widget.toggleSearchMenu(show: true, query: query);
              break;
            case SearchDisplayMode.fullScreen:
              widget.onClose();
              launchUrl(
                Uri.parse(engine.buildUrl(query)),
                mode: LaunchMode.inAppWebView,
              );
              break;
            case SearchDisplayMode.external:
              widget.onClose();
              launchUrl(
                Uri.parse(engine.buildUrl(query)),
                mode: LaunchMode.externalApplication,
              );
              break;
          }
        },
        icon: const Icon(EvaIcons.globe),
        text: L10n.of(context).contextMenuSearch,
      ),
      (
        onTap: () {
          widget.onClose();
          ExcerptShareService.showShareExcerpt(
            context: context,
            bookTitle: epubPlayerKey.currentState!.book.title,
            author: epubPlayerKey.currentState!.book.author,
            excerpt: widget.annoContent,
            chapter: epubPlayerKey.currentState!.chapterTitle,
          );
        },
        icon: const Icon(EvaIcons.share_outline),
        text: L10n.of(context).contextMenuShare,
      ),
    ];
    final primary = <_Action>[
      (
        onTap: () {
          final navigator = Navigator.of(context);
          final book = epubPlayerKey.currentState?.book.title ?? '';
          widget.onClose();
          showOfflineDictionary(
            navigator,
            selection: widget.annoContent,
            book: book,
            contextText: widget.contextText,
          );
        },
        icon: const Icon(Icons.menu_book_outlined),
        text: L10n.of(context).dictionaryLookup,
      ),
      (
        onTap: widget.toggleTranslationMenu,
        icon: const Icon(Icons.translate),
        text: L10n.of(context).contextMenuTranslate,
      ),
      if (EnvVar.enableAIFeature)
        (
          onTap: _openAiSkills,
          icon: const Icon(Icons.auto_awesome_outlined),
          text: L10n.of(context).contextMenuAiSkills,
        ),
      (
        onTap: () {
          Clipboard.setData(ClipboardData(text: widget.annoContent));
          AnxToast.show(L10n.of(context).notesPageCopied);
          widget.onClose();
        },
        icon: const Icon(EvaIcons.copy),
        text: L10n.of(context).contextMenuCopy,
      ),
      if (!widget.footnote)
        (
          text: l10n.contextMenuHighlight,
          icon: const Icon(Icons.border_color_outlined),
          onTap: () => setState(() => _palette = !_palette),
        ),
    ];

    Widget button(_Action action, {bool selected = false}) {
      final foreground = selected ? colors.primary : colors.onSurface;
      return Tooltip(
        message: action.text,
        child: Semantics(
          selected: selected,
          button: true,
          child: Material(
            color: selected
                ? colors.primary.withValues(alpha: .11)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(13),
            child: InkWell(
              onTap: action.onTap,
              borderRadius: BorderRadius.circular(13),
              child: SizedBox(
                height: showLabels ? 54 : 46,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconTheme(
                      data: IconThemeData(size: 21, color: foreground),
                      child: action.icon,
                    ),
                    if (showLabels) ...[
                      const SizedBox(height: 3),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            action.text,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.2,
                              fontWeight: FontWeight.w600,
                              color: foreground,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final slots = (constraints.maxWidth / 51).floor().clamp(3, 6);
              final mainCount = slots - 1;
              final overflow = [...primary.skip(mainCount), ...secondary];
              return Row(
                children: [
                  for (final action in primary.take(mainCount))
                    Expanded(
                      child: button(
                        action,
                        selected: action.text == l10n.contextMenuTranslate &&
                                widget.translating ||
                            action.text == l10n.contextMenuHighlight &&
                                _palette,
                      ),
                    ),
                  Expanded(
                    child: MenuAnchor(
                      menuChildren: [
                        for (final action in overflow)
                          MenuItemButton(
                            leadingIcon: action.icon,
                            onPressed: action.onTap,
                            child: Text(action.text),
                          ),
                      ],
                      builder: (context, controller, _) => button((
                        icon: const Icon(Icons.more_horiz_rounded),
                        text: l10n.more,
                        onTap: () => controller.isOpen
                            ? controller.close()
                            : controller.open(),
                      )),
                    ),
                  ),
                ],
              );
            },
          ),
          if (_palette && !widget.footnote) ...[
            const Divider(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if ((noteId ?? widget.id) != null)
                    Tooltip(
                      message: deleteConfirm
                          ? l10n.contextMenuConfirm
                          : l10n.contextMenuDelete,
                      child: iconButton(
                        onPressed: deleteHandler,
                        icon: deleteIcon(),
                      ),
                    ),
                  for (final type in notesType)
                    Tooltip(
                      message: type.type == 'highlight'
                          ? l10n.contextMenuHighlight
                          : l10n.contextMenuUnderline,
                      child: typeButton(type.type, type.icon),
                    ),
                  for (final color in notesColors) colorButton(color),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

typedef _Action = ({String text, Icon icon, VoidCallback onTap});
