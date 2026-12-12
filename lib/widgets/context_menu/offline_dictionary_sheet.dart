import 'package:audioplayers/audioplayers.dart';
import 'package:anx_reader/service/ai/reading_study.dart';
import 'package:anx_reader/dao/vocabulary.dart';
import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/models/vocabulary_entry.dart';
import 'package:anx_reader/page/settings_page/offline_dictionaries.dart';
import 'package:anx_reader/page/vocabulary_page.dart';
import 'package:anx_reader/service/dictionary/dictionary_catalog.dart';
import 'package:anx_reader/service/dictionary/stardict_library.dart';
import 'package:anx_reader/utils/env_var.dart';
import 'package:flutter/material.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> showOfflineDictionary(
  NavigatorState navigator, {
  required String selection,
  required String book,
  String? contextText,
}) async {
  final useAi = await showModalBottomSheet<String>(
    context: navigator.context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => PointerInterceptor(
      child: _OfflineDictionarySheet(
          selection: selection, book: book, contextText: contextText),
    ),
  );
  if (useAi != null && navigator.mounted) {
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (context) => VocabularyPickerPage(
          title: L10n.of(context).vocabularyLookup,
          passage: useAi,
          contextText: contextText,
          source: book,
        ),
      ),
    );
  }
}

class _OfflineDictionarySheet extends StatefulWidget {
  const _OfflineDictionarySheet(
      {required this.selection, required this.book, this.contextText});
  final String? contextText;

  final String selection;
  final String book;

  @override
  State<_OfflineDictionarySheet> createState() =>
      _OfflineDictionarySheetState();
}

class _OfflineDictionarySheetState extends State<_OfflineDictionarySheet> {
  AudioPlayer? _player;
  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  Future<void> _openMedia(VocabularyEntry entry, String name) async {
    try {
      final data = await entry.media[name]!();
      if (!mounted || data == null) return;
      if (_image(name)) {
        await showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
                    content: InteractiveViewer(
                        child: Image.memory(data,
                            cacheWidth: 1000,
                            errorBuilder: (_, __, ___) =>
                                const Icon(Icons.broken_image_outlined))),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(L10n.of(ctx).close))
                    ]));
      } else {
        await (_player ??= AudioPlayer()).play(BytesSource(data));
      }
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(L10n.of(context).dictionaryOperationFailed)));
    }
  }

  bool _image(String name) => RegExp(r'\.(png|jpe?g|webp)$').hasMatch(name);
  late String _term = widget.selection;
  late Future<List<VocabularyEntry>> _entries = starDictLibrary.lookup(
    widget.selection,
  );
  final _selected = <VocabularyEntry>{};
  bool _saving = false;
  String? _saveStatus;

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const OfflineDictionariesPage()),
    );
    if (!mounted) return;
    _reload();
  }

  void _reload() {
    setState(() {
      _selected.clear();
      _saveStatus = null;
      _entries = starDictLibrary.lookup(_term);
    });
  }

  Future<void> _save() async {
    final entries = _selected.toList();
    setState(() {
      _saving = true;
      _saveStatus = null;
    });
    try {
      await vocabularyDao.saveAll(
        entries,
        widget.book,
        includeEntrySource: true,
      );
      if (!mounted) return;
      setState(() {
        _selected.clear();
        _saveStatus = L10n.of(context).commonSaved;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _saveStatus = L10n.of(context).dictionarySaveFailed);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final phrases = phraseHints(widget.selection, widget.contextText);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.60,
      minChildSize: 0.40,
      maxChildSize: 0.93,
      builder: (context, scrollController) => Column(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 6, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _term,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  onPressed: _saving ? null : _openSettings,
                  tooltip: l10n.dictionarySettings,
                  icon: const Icon(Icons.settings_outlined),
                ),
              ],
            ),
          ),
          if (phrases.isNotEmpty)
            SizedBox(
                height: 44,
                child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      for (final p in [widget.selection, ...phrases])
                        Padding(
                            padding: const EdgeInsetsDirectional.only(end: 6),
                            child: ChoiceChip(
                              showCheckmark: false,
                              label: Text(p),
                              selected: _term == p,
                              onSelected: _saving
                                  ? null
                                  : (_) => setState(() {
                                        _term = p;
                                        _selected.clear();
                                        _saveStatus = null;
                                        _entries = starDictLibrary.lookup(p);
                                      }),
                            )),
                    ])),
          Expanded(
            child: FutureBuilder<List<VocabularyEntry>>(
              future: _entries,
              builder: (context, snapshot) {
                final entries = snapshot.connectionState == ConnectionState.done
                    ? snapshot.data
                    : null;
                if (entries == null || entries.isEmpty) {
                  return ListView(
                    controller: scrollController,
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (snapshot.hasError)
                        TextButton(
                          onPressed: _reload,
                          child: Text(l10n.dictionaryRetry),
                        )
                      else if (entries == null)
                        const Center(child: CircularProgressIndicator())
                      else ...[
                        Text(
                          l10n.dictionaryNoMatch,
                          textAlign: TextAlign.center,
                        ),
                        TextButton(
                          onPressed: _openSettings,
                          child: Text(l10n.dictionaryImport),
                        ),
                      ],
                    ],
                  );
                }
                return ListView.builder(
                  controller: scrollController,
                  itemCount: entries.length,
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    final definition = CheckboxListTile(
                      value: _selected.contains(entry),
                      onChanged: _saving
                          ? null
                          : (checked) => setState(() {
                                _saveStatus = null;
                                if (checked == true) {
                                  _selected.add(entry);
                                } else {
                                  _selected.remove(entry);
                                }
                              }),
                      title: Text(entry.term),
                      subtitle: Text(
                        [
                          entry.source,
                          if (entry.reading.isNotEmpty) entry.reading,
                          entry.definition,
                        ].join('\n'),
                      ),
                    );
                    final tile = entry.media.isEmpty
                        ? definition
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                                definition,
                                Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                        start: 12),
                                    child: Wrap(children: [
                                      for (final name in entry.media.keys)
                                        IconButton(
                                            tooltip: name,
                                            icon: Icon(_image(name)
                                                ? Icons.image_outlined
                                                : Icons.volume_up_outlined),
                                            onPressed: () =>
                                                _openMedia(entry, name)),
                                    ])),
                              ]);
                    final source = DictionaryPack.originalWiktionaryEntry(
                      entry.source,
                      entry.term,
                    );
                    if (source == null) return tile;
                    return Row(
                      children: [
                        Expanded(child: tile),
                        IconButton(
                          tooltip: l10n.dictionaryOpenSource,
                          onPressed: () => launchUrl(
                            source,
                            mode: LaunchMode.externalApplication,
                          ),
                          icon: const Icon(Icons.open_in_new, size: 18),
                        ),
                        const SizedBox(width: 8),
                      ],
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_saveStatus case final status?)
                  Semantics(liveRegion: true, child: Text(status)),
                if (EnvVar.enableAIFeature)
                  TextButton.icon(
                    onPressed:
                        _saving ? null : () => Navigator.of(context).pop(_term),
                    icon: const Icon(Icons.auto_awesome, size: 18),
                    label: Text(l10n.vocabularyLookup),
                  ),
                FilledButton(
                  onPressed: _selected.isEmpty || _saving ? null : _save,
                  child: Text(l10n.vocabularySaveSelected),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
