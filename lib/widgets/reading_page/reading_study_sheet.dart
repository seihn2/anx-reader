import 'dart:async';
import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/models/book.dart';
import 'package:anx_reader/service/ai/index.dart';
import 'package:anx_reader/service/ai/reading_study.dart';
import 'package:anx_reader/utils/ai_reasoning_parser.dart';
import 'package:anx_reader/widgets/markdown/styled_markdown.dart';
import 'package:flutter/material.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

Future<void> editBookMemory(BuildContext context, Book book,
    [String? add]) async {
  final l = L10n.of(context);
  final controller = TextEditingController(
      text: [bookMemory(book), if (add != null) add]
          .where((s) => s.isNotEmpty)
          .join('\n'));
  final result = await showDialog<String>(
      context: context,
      builder: (ctx) => PointerInterceptor(
              child: AlertDialog(
            title: Text(l.bookMemory),
            content: SingleChildScrollView(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                  Text(book.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(ctx).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Text(l.memoryHint, style: Theme.of(ctx).textTheme.bodySmall),
                  const SizedBox(height: 14),
                  TextField(
                      controller: controller,
                      minLines: 4,
                      maxLines: 8,
                      maxLength: 800,
                      decoration: InputDecoration(
                          border: const OutlineInputBorder(),
                          hintText: l.memoryExample)),
                ])),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(l.commonCancel)),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, controller.text),
                  child: Text(l.commonSave)),
            ],
          )));
  if (result != null) await saveBookMemory(book, result);
  // Keep the controller alive until the dialog transition finishes.
  await Future<void>.delayed(const Duration(milliseconds: 350));
  controller.dispose();
}

Future<void> showReadingStudy(BuildContext context,
        {required StudyStep first,
        required String text,
        String? surrounding,
        required Book book,
        String? chapter}) =>
    showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        isScrollControlled: true,
        constraints: const BoxConstraints(maxWidth: 680),
        builder: (_) => PointerInterceptor(
            child: SafeArea(
                child: _StudySheet(
                    first: first,
                    text: text,
                    surrounding: surrounding,
                    book: book,
                    chapter: chapter))));

class _StudySheet extends StatefulWidget {
  const _StudySheet(
      {required this.first,
      required this.book,
      required this.text,
      this.surrounding,
      this.chapter});
  final StudyStep first;
  final String text;
  final String? surrounding;
  final Book book;
  final String? chapter;
  @override
  State<_StudySheet> createState() => _StudySheetState();
}

class _StudySheetState extends State<_StudySheet> {
  final _answers = <StudyStep, String>{};
  StreamSubscription<String>? _stream;
  late StudyStep _step = widget.first;
  bool _busy = false;
  bool _error = false;
  final _scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    if (widget.text.trim().isNotEmpty) _run(_step);
  }

  @override
  void dispose() {
    _stream?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _run(StudyStep step, {bool retry = false}) {
    if (_busy) return;
    final cached = !retry && _answers.containsKey(step);
    setState(() {
      _step = step;
      _busy = !cached;
      _error = false;
      if (retry) _answers.remove(step);
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (cached) return;
    void fail() {
      if (mounted)
        setState(() {
          _busy = false;
          _error = true;
          _answers.remove(step);
        });
    }

    final messages = studyMessages(step, widget.text,
        surrounding: widget.surrounding, memory: bookMemory(widget.book));
    _stream =
        aiGenerateStream(messages, independent: true, regenerate: retry).listen(
            (raw) {
              if (!mounted) return;
              if (raw.startsWith('Error: ')) {
                fail();
                return;
              }
              setState(() =>
                  _answers[step] = splitReasoningEnvelope(raw).answerContent);
            },
            onError: (Object _) => fail(),
            cancelOnError: true,
            onDone: () {
              if (!mounted) return;
              if ((_answers[step] ?? '').trim().isEmpty) {
                fail();
                return;
              }
              setState(() => _busy = false);
            });
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final theme = Theme.of(context);
    final recap = _step == StudyStep.recap;
    final progressive = widget.first == StudyStep.clue;
    final points = widget.text.runes.toList();
    final excerpt = recap && points.length > 160
        ? '…${String.fromCharCodes(points.skip(points.length - 160))}'
        : widget.text;
    final stages = {
      StudyStep.clue: l.studyClue,
      StudyStep.structure: l.studyStructure,
      StudyStep.translation: l.studyTranslation
    };
    return FractionallySizedBox(
        heightFactor: .82,
        child: Column(children: [
          Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 8, 4),
              child: Row(children: [
                Expanded(
                    child: Text(
                        recap
                            ? l.storyRecap
                            : progressive
                                ? l.progressiveReading
                                : l.sentenceAnalysis,
                        style: theme.textTheme.titleLarge)),
                IconButton(
                    tooltip: l.bookMemory,
                    icon: const Icon(Icons.bookmarks_outlined),
                    onPressed: () => editBookMemory(context, widget.book)),
                IconButton(
                    tooltip: l.close,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close)),
              ])),
          Expanded(
              child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                  children: [
                if (recap)
                  Text(
                      widget.chapter?.isNotEmpty == true
                          ? widget.chapter!
                          : widget.book.title,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(color: theme.colorScheme.primary)),
                if (recap) Text(l.recapLimit, style: theme.textTheme.bodySmall),
                const SizedBox(height: 12),
                Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: .58),
                        borderRadius: BorderRadius.circular(14)),
                    child: SelectableText(
                        excerpt.trim().isEmpty ? l.recapEmpty : excerpt,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(height: 1.55))),
                if (progressive) ...[
                  const SizedBox(height: 10),
                  Wrap(spacing: 6, children: [
                    for (final s in stages.entries)
                      ChoiceChip(
                          showCheckmark: false,
                          label: Text(s.value),
                          selected: _step == s.key,
                          onSelected: _busy ? null : (_) => _run(s.key))
                  ]),
                ],
                const SizedBox(height: 16),
                if (_busy) const LinearProgressIndicator(minHeight: 2),
                if (_error) ...[
                  Text(l.studyError),
                  TextButton(
                      onPressed: () => _run(_step, retry: true),
                      child: Text(l.aiRegenerate)),
                ] else if (_answers[_step]?.isNotEmpty == true) ...[
                  StyledMarkdown(data: _answers[_step]!, selectable: true),
                  if (!_busy)
                    Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                            icon: const Icon(Icons.bookmark_add_outlined),
                            label: Text(l.saveMemory),
                            onPressed: () => editBookMemory(
                                context, widget.book, _answers[_step]))),
                ],
              ])),
        ]));
  }
}
