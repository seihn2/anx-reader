import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive_io.dart' as zip;
import 'package:path/path.dart' as path;

import 'stardict_format.dart';
import 'mdict_import.dart';

const _maxIfoBytes = 64 * 1024;
const _maxIndexBytes = 256 * 1024 * 1024;
const _maxDictionaryBytes = 2 * 1024 * 1024 * 1024;
const _maxZipDirectoryBytes = 4 * 1024 * 1024;
const _ioChunkBytes = 64 * 1024;

typedef PreparedStarDict = ({
  StarDictInfo info,
  File index,
  File data,
  File? synonyms,
});

Future<PreparedStarDict> prepareStarDict(
  List<String> selection,
  String stagingDirectory,
) =>
    Isolate.run(() => _prepareStarDict(selection, stagingDirectory));

Future<PreparedStarDict> _prepareStarDict(
  List<String> selection,
  String stagingDirectory,
) async {
  if (selection.any((p) => p.toLowerCase().endsWith('.mdx'))) {
    return prepareMDict(selection, stagingDirectory);
  }
  final sources =
      selection.length == 1 && selection.single.toLowerCase().endsWith('.zip')
          ? await _unpackBundle(File(selection.single), stagingDirectory)
          : _findBundle({
              for (final filename in selection)
                path.basename(filename): File(filename),
            });

  final ifo = sources['.ifo']!;
  if (await ifo.length() > _maxIfoBytes) {
    throw const FormatException('StarDict metadata is too large');
  }
  final info = StarDictInfo.parse(await ifo.readAsString());
  if (info.indexSize > _maxIndexBytes) {
    throw const FormatException('StarDict index is too large');
  }

  File staged(String name) => File(path.join(stagingDirectory, name));
  final packedIndex = sources['.idx.gz'];
  final index = sources['.idx'] ?? staged('index');
  if (packedIndex != null) {
    await _writeLimited(
      gzip.decoder.bind(packedIndex.openRead()),
      index,
      info.indexSize,
    );
  }
  if (await index.length() != info.indexSize) {
    throw const FormatException(
      'StarDict index size does not match its metadata',
    );
  }

  final data = staged('definitions');
  final packedData = sources['.dict.dz'];
  await _writeLimited(
    packedData == null
        ? sources['.dict']!.openRead()
        : gzip.decoder.bind(packedData.openRead()),
    data,
    _maxDictionaryBytes,
  );
  final synonyms = sources['.syn'];
  if (synonyms != null && await synonyms.length() > _maxIndexBytes) {
    throw const FormatException('StarDict synonym index is too large');
  }
  return (info: info, index: index, data: data, synonyms: synonyms);
}

const _extensions = ['.ifo', '.idx.gz', '.idx', '.dict.dz', '.dict', '.syn'];

Map<String, T> _findBundle<T>(Map<String, T> entries) {
  final bundles = <String, Map<String, T>>{};
  for (final entry in entries.entries) {
    final name = entry.key.toLowerCase();
    for (final suffix in _extensions) {
      if (!name.endsWith(suffix)) continue;
      final stem = name.substring(0, name.length - suffix.length);
      final bundle = bundles.putIfAbsent(stem, () => {});
      if (bundle.containsKey(suffix)) {
        throw const FormatException('Duplicate file in StarDict bundle');
      }
      bundle[suffix] = entry.value;
      break;
    }
  }
  final candidates = bundles.values.where(
    (bundle) =>
        bundle.containsKey('.ifo') &&
        (bundle.containsKey('.idx') != bundle.containsKey('.idx.gz')) &&
        (bundle.containsKey('.dict') != bundle.containsKey('.dict.dz')),
  );
  if (candidates.length != 1) {
    throw const FormatException('Select one complete StarDict bundle');
  }
  return candidates.single;
}

Future<Map<String, File>> _unpackBundle(File file, String directory) async {
  await _validateZipDirectory(file);
  final input = zip.InputFileStream(file.path);
  try {
    final entries = <String, zip.ZipFileHeader>{};
    for (final header in zip.ZipDirectory.read(input).fileHeaders) {
      final name = header.filename.replaceAll('\\', '/');
      final fileType = ((header.externalFileAttributes ?? 0) >> 16) & 0xf000;
      if (name.isEmpty ||
          name.startsWith('/') ||
          name.contains(':') ||
          name.contains('\x00') ||
          name.split('/').contains('..') ||
          fileType == 0xa000) {
        throw const FormatException('Unsafe file path in StarDict ZIP');
      }
      if (name.endsWith('/') || fileType == 0x4000) continue;
      if (entries.containsKey(name)) {
        throw const FormatException('Duplicate file path in StarDict ZIP');
      }
      entries[name] = header;
    }
    final bundle = _findBundle(entries);
    final unpacked = <String, File>{};
    for (final entry in bundle.entries) {
      final header = entry.value;
      final maxBytes = switch (entry.key) {
        '.ifo' => _maxIfoBytes,
        '.dict' || '.dict.dz' => _maxDictionaryBytes,
        _ => _maxIndexBytes,
      };
      final item = header.file!;
      final size = header.uncompressedSize!;
      if (size < 0 ||
          size > maxBytes ||
          ((item.flags | header.generalPurposeBitFlag) & 1) != 0) {
        throw const FormatException(
          'Encrypted or oversized StarDict ZIP entry',
        );
      }
      final raw = _zipBytes(item.rawContent!);
      final content = switch (item.compressionMethod) {
        zip.ZipFile.zipCompressionStore => raw,
        zip.ZipFile.zipCompressionDeflate => ZLibDecoder(raw: true).bind(raw),
        _ => throw const FormatException('Unsupported ZIP compression'),
      };
      // Use fixed destinations. Archive entry names never become output paths.
      final destination = File(path.join(directory, 'bundle' + entry.key));
      var crc = 0;
      final actualSize = await _writeLimited(
        content.map((chunk) {
          crc = zip.getCrc32(chunk, crc);
          return chunk;
        }),
        destination,
        size,
      );
      if (actualSize != size || crc != header.crc32) {
        throw const FormatException('Corrupt StarDict ZIP entry');
      }
      unpacked[entry.key] = destination;
    }
    return unpacked;
  } on zip.ArchiveException {
    throw const FormatException('Invalid StarDict ZIP');
  } finally {
    input.closeSync();
  }
}

Stream<List<int>> _zipBytes(zip.InputStreamBase raw) async* {
  while (raw.length > 0) {
    yield raw.readBytes(math.min(raw.length, _ioChunkBytes)).toUint8List();
  }
}

/// archive reads the central directory as one buffer, so check its size and
/// position before opening the archive. These limits do not bound file bodies.
Future<void> _validateZipDirectory(File file) async {
  final handle = await file.open();
  try {
    final length = await handle.length();
    final window = math.min(length, 65557);
    await handle.setPosition(length - window);
    final bytes = ByteData.sublistView(await handle.read(window));
    for (var end = window - 22; end >= 0; end--) {
      if (bytes.getUint32(end, Endian.little) != 0x06054b50 ||
          end + 22 + bytes.getUint16(end + 20, Endian.little) != window) {
        continue;
      }
      final count = bytes.getUint16(end + 10, Endian.little);
      final size = bytes.getUint32(end + 12, Endian.little);
      final offset = bytes.getUint32(end + 16, Endian.little);
      if (size <= _maxZipDirectoryBytes &&
          count <= 4096 &&
          bytes.getUint16(end + 4, Endian.little) == 0 &&
          bytes.getUint16(end + 6, Endian.little) == 0 &&
          bytes.getUint16(end + 8, Endian.little) == count &&
          offset + size <= length - window + end) {
        return;
      }
      break;
    }
    throw const FormatException(
      'Invalid or unsupported StarDict ZIP directory',
    );
  } finally {
    await handle.close();
  }
}

Future<int> _writeLimited(
  Stream<List<int>> source,
  File target,
  int limit,
) async {
  final handle = await target.open(mode: FileMode.write);
  var size = 0;
  try {
    await for (final bytes in source) {
      size += bytes.length;
      if (size > limit) {
        throw const FormatException('StarDict data exceeds the expected size');
      }
      await handle.writeFrom(bytes);
    }
    return size;
  } finally {
    await handle.close();
  }
}
