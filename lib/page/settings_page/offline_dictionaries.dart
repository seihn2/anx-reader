import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/service/dictionary/stardict_library.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'dictionary_catalog_page.dart';

class OfflineDictionariesPage extends StatefulWidget {
  const OfflineDictionariesPage({super.key});

  @override
  State<OfflineDictionariesPage> createState() =>
      _OfflineDictionariesPageState();
}

class _OfflineDictionariesPageState extends State<OfflineDictionariesPage> {
  late Future<List<InstalledStarDict>> _dictionaries = starDictLibrary.list();
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L10n.of(context).dictionaryOperationFailed)),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _dictionaries = starDictLibrary.list();
        });
      }
    }
  }

  Future<void> _import() => _run(() async {
    final selection = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      dialogTitle: mounted ? L10n.of(context).dictionaryImport : null,
    );
    if (selection == null) return;
    final paths = selection.files
        .map((file) => file.path)
        .whereType<String>()
        .toList();
    if (paths.length != selection.files.length) {
      throw const FormatException(
        'Selected dictionary files are not available',
      );
    }
    await starDictLibrary.importFiles(paths);
  });

  Future<void> _openCatalog() async {
    final installed = await _dictionaries.then<List<InstalledStarDict>?>(
      (dictionaries) => dictionaries,
      onError: (Object _) => null,
    );
    if (!mounted || _busy) return;
    if (installed == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L10n.of(context).dictionaryOperationFailed)),
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DictionaryCatalogPage(
          installedIds: installed
              .map((dictionary) => dictionary.catalogId)
              .nonNulls
              .toSet(),
          onInstalled: () {
            if (mounted) {
              setState(() => _dictionaries = starDictLibrary.list());
            }
          },
        ),
      ),
    );
  }

  Future<void> _remove(InstalledStarDict dictionary) async {
    final l10n = L10n.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.dictionaryRemove),
        content: Text(dictionary.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              MaterialLocalizations.of(dialogContext).cancelButtonLabel,
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.dictionaryRemove),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      await _run(() => starDictLibrary.remove(dictionary.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.dictionarySettings)),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: FutureBuilder<List<InstalledStarDict>>(
              future: _dictionaries,
              builder: (context, snapshot) {
                final list = snapshot.data;
                if (list == null) {
                  return Center(
                    child: snapshot.hasError
                        ? TextButton(
                            onPressed: _busy
                                ? null
                                : () => setState(
                                    () =>
                                        _dictionaries = starDictLibrary.list(),
                                  ),
                            child: Text(l10n.dictionaryRetry),
                          )
                        : const CircularProgressIndicator(),
                  );
                }
                if (list.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        l10n.dictionaryImportHint,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                return ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: list.length,
                  onReorderItem: (from, to) {
                    if (_busy) return;
                    final order = list
                        .map((dictionary) => dictionary.id)
                        .toList();
                    final id = order.removeAt(from);
                    order.insert(to, id);
                    _run(() => starDictLibrary.reorder(order));
                  },
                  itemBuilder: (context, index) {
                    final dictionary = list[index];
                    return ListTile(
                      key: ValueKey(dictionary.id),
                      title: Text(dictionary.title),
                      subtitle: Text(
                        l10n.dictionaryWordCount(dictionary.wordCount),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            onPressed: _busy ? null : () => _remove(dictionary),
                            tooltip: l10n.dictionaryRemove,
                            icon: const Icon(Icons.delete_outline),
                          ),
                          ReorderableDragStartListener(
                            enabled: !_busy && list.length > 1,
                            index: index,
                            child: const Padding(
                              padding: EdgeInsets.all(8),
                              child: Icon(Icons.drag_handle),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : _openCatalog,
              icon: const Icon(Icons.download_outlined),
              label: Text(l10n.dictionaryCatalog),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _import,
              icon: const Icon(Icons.file_open_outlined),
              label: Text(l10n.dictionaryImport),
            ),
          ],
        ),
      ),
    );
  }
}
