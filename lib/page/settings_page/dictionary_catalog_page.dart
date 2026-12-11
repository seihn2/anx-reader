import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/service/dictionary/dictionary_catalog.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class DictionaryCatalogPage extends StatefulWidget {
  const DictionaryCatalogPage({
    required this.installedIds,
    required this.onInstalled,
    super.key,
  });

  final Set<String> installedIds;
  final VoidCallback onInstalled;

  @override
  State<DictionaryCatalogPage> createState() => _DictionaryCatalogPageState();
}

class _DictionaryCatalogPageState extends State<DictionaryCatalogPage> {
  late final _installed = {...widget.installedIds};
  DictionaryPack? _active;
  double? _progress;

  Future<void> _install(DictionaryPack pack) async {
    if (_active != null) return;
    final onInstalled = widget.onInstalled;
    setState(() {
      _active = pack;
      _progress = 0;
    });
    try {
      await installDictionaryPack(
        pack,
        onProgress: (progress) {
          if (mounted && progress - (_progress ?? 0) >= 0.01) {
            setState(() => _progress = progress);
          }
        },
        onImport: () {
          if (mounted) setState(() => _progress = null);
        },
      );
      onInstalled();
      if (mounted) _installed.add(pack.id);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L10n.of(context).dictionaryDownloadFailed)),
        );
      }
    } finally {
      if (mounted) setState(() => _active = null);
    }
  }

  Future<void> _showSource(DictionaryPack pack) async {
    final l10n = L10n.of(context);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(pack.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(switch (pack) {
              DictionaryPack.englishEnglish => l10n.dictionaryWordNetSource,
              DictionaryPack.chineseChinese => l10n.dictionaryMoeSource,
              _ => l10n.dictionaryWiktionarySource,
            }),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => launchUrl(
                Uri.parse(pack.sourceUrl),
                mode: LaunchMode.externalApplication,
              ),
              child: Text(l10n.dictionaryOpenSource),
            ),
            TextButton(
              onPressed: () => launchUrl(
                Uri.parse(pack.licenseUrl),
                mode: LaunchMode.externalApplication,
              ),
              child: Text(pack.license),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MaterialLocalizations.of(context).closeButtonLabel),
          ),
        ],
      ),
    );
  }

  String _languagePair(DictionaryPack pack, L10n l10n) => switch (pack) {
    DictionaryPack.englishEnglish => l10n.dictionaryEnglishEnglish,
    DictionaryPack.englishChinese => l10n.dictionaryEnglishChinese,
    DictionaryPack.japaneseChinese => l10n.dictionaryJapaneseChinese,
    DictionaryPack.japaneseJapanese => l10n.dictionaryJapaneseJapanese,
    DictionaryPack.chineseChinese => l10n.dictionaryChineseChinese,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.dictionaryCatalog)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          for (final pack in DictionaryPack.values)
            ListTile(
              title: Text(_languagePair(pack, l10n)),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(pack.title),
                  if (_active == pack)
                    _progress == null
                        ? Text(l10n.dictionaryInstalling)
                        : Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: LinearProgressIndicator(value: _progress),
                          )
                  else
                    Text(
                      _installed.contains(pack.id)
                          ? l10n.dictionaryInstalled
                          : '${(pack.downloadBytes / (1024 * 1024)).toStringAsFixed(1)} MB',
                    ),
                ],
              ),
              onTap: () => _showSource(pack),
              trailing: _installed.contains(pack.id)
                  ? const Icon(Icons.check_circle_outline)
                  : IconButton(
                      tooltip: l10n.dictionaryDownload,
                      onPressed: _active == null ? () => _install(pack) : null,
                      icon: const Icon(Icons.download_outlined),
                    ),
            ),
        ],
      ),
    );
  }
}
