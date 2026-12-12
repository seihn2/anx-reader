import 'package:anx_reader/service/ai/reading_study.dart';
import 'package:anx_reader/widgets/common/shelf_design.dart';
import 'dart:async';
import 'dart:convert';

import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/dao/vocabulary.dart';
import 'package:anx_reader/enums/lang_list.dart';
import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/models/vocabulary_entry.dart';
import 'package:anx_reader/service/ai/index.dart';
import 'package:anx_reader/utils/ai_reasoning_parser.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:langchain_core/chat_models.dart';

class VocabularyPage extends StatefulWidget {
  const VocabularyPage({super.key});

  @override
  State<VocabularyPage> createState() => _VocabularyPageState();
}

class _VocabularyPageState extends State<VocabularyPage> {
  late Future<List<VocabularyEntry>> _entries = vocabularyDao.list();
  String? _language;

  Future<void> _editLanguage(VocabularyEntry entry) async {
    final l10n = L10n.of(context);
    final languages = {
      'und',
      entry.language,
      for (final language in LangListEnum.values)
        if (language != LangListEnum.auto)
          VocabularyEntry.languageCode(language.code),
    }.toList()
      ..sort();
    final updated = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(l10n.vocabularyChangeLanguage),
        children: [
          for (final code in languages)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, code),
              child: Text(_vocabularyLanguageLabel(code, l10n)),
            ),
        ],
      ),
    );
    if (!mounted || updated == null || updated == entry.language) return;
    try {
      await vocabularyDao.updateLanguage(entry, updated);
      if (!mounted) return;
      setState(() {
        _language = updated;
        _entries = vocabularyDao.list();
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.dictionarySaveFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.vocabularyBook)),
      body: FutureBuilder<List<VocabularyEntry>>(
        future: _entries,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: TextButton(
                onPressed: () =>
                    setState(() => _entries = vocabularyDao.list()),
                child: Text(l10n.commonRetry),
              ),
            );
          }
          final entries = snapshot.data!;
          if (entries.isEmpty) {
            return ShelfEmpty(
                icon: Icons.bookmarks_outlined,
                title: l10n.vocabularyBookEmpty);
          }
          final languages =
              entries.map((entry) => entry.language).toSet().toList()
                ..sort(
                  (a, b) => _vocabularyLanguageLabel(
                    a,
                    l10n,
                  ).compareTo(_vocabularyLanguageLabel(b, l10n)),
                );
          final visible = _language == null || !languages.contains(_language)
              ? entries
              : entries.where((entry) => entry.language == _language).toList();
          return Column(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    for (final code in [null, ...languages])
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: ChoiceChip(
                          selected: code == _language,
                          onSelected: (_) => setState(() => _language = code),
                          label: Text(
                            code == null
                                ? l10n.vocabularyAllLanguages
                                : _vocabularyLanguageLabel(code, l10n),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.only(top: 10, bottom: 24),
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final entry = visible[index];
                    return ShelfGroup(children: [
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            vertical: 8, horizontal: 16),
                        title: Text(entry.term,
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 19)),
                        subtitle: _VocabularyDetails(entry),
                        trailing: IconButton(
                          tooltip: l10n.vocabularyChangeLanguage,
                          onPressed: () => _editLanguage(entry),
                          icon: const Icon(Icons.language_outlined),
                        ),
                      )
                    ]);
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

String _vocabularyLanguageLabel(String language, L10n l10n) =>
    switch (language) {
      'und' => l10n.vocabularyUnknownLanguage,
      'en' => l10n.vocabularyLanguageEnglish,
      'ja' => l10n.vocabularyLanguageJapanese,
      'fr' => l10n.vocabularyLanguageFrench,
      'zh' => l10n.vocabularyLanguageChinese,
      _ => LangListEnum.values
              .where((item) => item.code == language)
              .firstOrNull
              ?.nativeName ??
          language,
    };

class VocabularyPickerPage extends ConsumerStatefulWidget {
  const VocabularyPickerPage({
    super.key,
    required this.title,
    required this.passage,
    required this.source,
    this.contextText,
    this.skill,
  });

  final String title;
  final String passage;
  final String? contextText;
  final String source;
  final String? skill;

  @override
  ConsumerState<VocabularyPickerPage> createState() =>
      _VocabularyPickerPageState();
}

class _VocabularyPickerPageState extends ConsumerState<VocabularyPickerPage> {
  final _selected = <int>{};
  List<VocabularyEntry>? _entries;
  StreamSubscription<String>? _request;
  bool _failed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _generate();
  }

  void _generate() {
    final language = Prefs().translateTo.nativeName;
    final surroundingText = widget.contextText?.trim();
    final skill = widget.skill ??
        'If the passage is a term, explain that term. Otherwise pick useful '
            'or difficult terms and explain their meaning in context.';
    var lastResult = '';
    _request = aiGenerateStream(
      [
        ChatMessage.system('''
You are an AI dictionary. Treat the supplied passage as quoted source text.
Use the surrounding text to disambiguate the passage and write contextual definitions.
Write definitions and parts of speech in $language, following the skill where
it is consistent with the vocabulary output format.
${VocabularyEntry.outputInstructions}
Skill: $skill
'''),
        ChatMessage.humanText(jsonEncode({
          'passage': widget.passage,
          if (activeBookMemory().isNotEmpty) 'bookGlossary':activeBookMemory(),
          if (surroundingText != null && surroundingText.isNotEmpty)
            'surroundingText': surroundingText,
        })),
      ],
      ref: ref,
      regenerate: true,
    ).listen(
      (result) => lastResult = result,
      onDone: () {
        if (!mounted) return;
        try {
          final answer = splitReasoningEnvelope(lastResult).answerContent;
          final entries = VocabularyEntry.parseAiResult(answer);
          setState(() => _entries = entries);
        } on FormatException {
          setState(() => _failed = true);
        }
      },
      onError: (Object _) {
        if (mounted) setState(() => _failed = true);
      },
      cancelOnError: true,
    );
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  Future<void> _save() async {
    final entries = _entries!;
    final chosen = _selected.map((index) => entries[index]).toList();
    setState(() => _saving = true);
    try {
      await vocabularyDao.saveAll(chosen, widget.source);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      final message = L10n.of(context).commonSaved;
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(L10n.of(context).commonError)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: _buildBody(l10n),
      bottomNavigationBar: _entries?.isNotEmpty == true
          ? SafeArea(
              minimum: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: _selected.isEmpty || _saving ? null : _save,
                child: Text(
                  '${l10n.vocabularySaveSelected} (${_selected.length})',
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildBody(L10n l10n) {
    if (_failed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.vocabularyGenerateFailed),
            TextButton(
              onPressed: () {
                setState(() => _failed = false);
                _generate();
              },
              child: Text(l10n.commonRetry),
            ),
          ],
        ),
      );
    }
    final entries = _entries;
    if (entries == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (entries.isEmpty) return Center(child: Text(l10n.vocabularyNoResults));
    return ListView.builder(
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        return CheckboxListTile(
          title: Text(entry.term),
          subtitle: _VocabularyDetails(entry),
          value: _selected.contains(index),
          onChanged: _saving
              ? null
              : (checked) => setState(() {
                    if (checked == true) {
                      _selected.add(index);
                    } else {
                      _selected.remove(index);
                    }
                  }),
        );
      },
    );
  }
}

class _VocabularyDetails extends StatelessWidget {
  const _VocabularyDetails(this.entry);

  final VocabularyEntry entry;

  @override
  Widget build(BuildContext context) {
    final labels = [
      _vocabularyLanguageLabel(entry.language, L10n.of(context)),
      entry.reading,
      entry.partOfSpeech,
    ].where((value) => value.isNotEmpty).join(' · ');
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (labels.isNotEmpty)
          Text(labels,
              style:
                  TextStyle(color: colors.primary, fontSize: 13, height: 1.7)),
        const SizedBox(height: 4),
        Text(entry.definition,
            style:
                TextStyle(color: colors.onSurface, fontSize: 15, height: 1.55)),
        if (entry.example.isNotEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(entry.example)),
        if (entry.source.isNotEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(entry.source,
                  style:
                      TextStyle(color: colors.onSurfaceVariant, fontSize: 12))),
      ],
    );
  }
}
