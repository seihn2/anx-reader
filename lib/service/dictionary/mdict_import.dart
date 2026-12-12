import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:hashlib/hashlib.dart' show ripemd128;
import 'package:path/path.dart' as path;
import 'stardict_format.dart';
import 'stardict_import.dart';

// Convert MDict v2 blocks to the reader's on-disk index without holding a
// dictionary in RAM. MDD names are database keys, never filesystem paths.
const _blockLimit = 32 * 1024 * 1024;
const _fileLimit = 2 * 1024 * 1024 * 1024;
void _check(bool ok) {
  if (!ok) throw const FormatException('Damaged or unsupported MDict file');
}

String mdictString(Uint8List bytes, bool wide) {
  if (!wide) return utf8.decode(bytes);
  _check(bytes.length.isEven);
  final view = ByteData.sublistView(bytes);
  return String.fromCharCodes(Iterable.generate(
      bytes.length ~/ 2, (i) => view.getUint16(i * 2, Endian.little)));
}

int _sum(Uint8List bytes) {
  var a = 1, b = 0;
  for (final c in bytes) {
    a = (a + c) % 65521;
    b = (a + b) % 65521;
  }
  return (b << 16) | a;
}

class _Cursor {
  _Cursor(this.data);
  final Uint8List data;
  late final view = ByteData.sublistView(data);
  int pos = 0;
  int number() {
    final n = view.getUint64(pos);
    pos += 8;
    _check(n >= 0 && n <= _fileLimit);
    return n;
  }

  void skipKey(int width) {
    final size = view.getUint16(pos);
    pos += 2 + (size + 1) * width;
    _check(pos <= data.length);
  }

  String key(bool wide) {
    final start = pos;
    while (data[pos] != 0 || (wide && data[pos + 1] != 0)) {
      pos += wide ? 2 : 1;
      _check(pos - start <= 2048);
    }
    final s = mdictString(Uint8List.sublistView(data, start, pos), wide);
    pos += wide ? 2 : 1;
    return s;
  }
}

class _BlockReader {
  _BlockReader(this.file);
  final RandomAccessFile file;
  Uint8List read(int n) {
    _check(n >= 0 && n <= _blockLimit);
    final bytes = file.readSync(n);
    _check(bytes.length == n);
    return bytes;
  }

  Future<Uint8List> block(int size, int decodedSize,
      {bool scramble = false}) async {
    _check(size >= 8 && decodedSize <= _blockLimit);
    final data = read(size);
    final numbers = ByteData.sublistView(data);
    final type = numbers.getUint32(0, Endian.little);
    final payload = Uint8List.sublistView(data, 8);
    if (scramble) {
      // MDict's standard index obfuscation (Encrypted=2). Never open
      // password-protected record blocks.
      final key =
          ripemd128.convert([...data.sublist(4, 8), 0x95, 0x36, 0, 0]).bytes;
      int previous = 0x36;
      for (var i = 0; i < payload.length; ++i) {
        final current = payload[i];
        payload[i] =
            ((current >> 4) | (current << 4)) ^ previous ^ i ^ key[i % 16];
        previous = current;
      }
    }
    _check(type == 0 || type == 2);
    final out = BytesBuilder(copy: false);
    if (type == 0) {
      out.add(payload);
    } else {
      await for (final chunk
          in ZLibDecoder().bind(Stream<List<int>>.value(payload))) {
        _check(out.length + chunk.length <= decodedSize);
        out.add(chunk);
      }
    }
    final result = out.takeBytes();
    _check(
        result.length == decodedSize && _sum(result) == numbers.getUint32(4));
    return result;
  }
}

String mediaKey(String name) =>
    starDictKey(name.replaceAll('\\', '/').replaceFirst(RegExp(r'^[./]+'), ''));

Future<PreparedStarDict> prepareMDict(
    List<String> paths, String staging) async {
  _check(paths.length == 1 || paths.length == 2);
  final mdx = paths.singleWhere((p) => p.toLowerCase().endsWith('.mdx'));
  final name = path.basenameWithoutExtension(mdx);
  final media = paths.where((p) => p != mdx).firstOrNull;
  _check(media == null ||
      path.basename(media).toLowerCase() == '$name.mdd'.toLowerCase());
  final data = File(path.join(staging, 'definitions'));
  final index = File(path.join(staging, 'index'));
  final output = data.openSync(mode: FileMode.write);
  int count = 0;
  bool utf16 = false;
  try {
    for (final input in [mdx, if (media != null) media]) {
      final isMedia = input == media;
      final base = output.positionSync();
      final reader = _BlockReader(File(input).openSync());
      final idx = (isMedia ? File(path.join(staging, 'resources')) : index)
          .openSync(mode: FileMode.write);
      try {
        final length = ByteData.sublistView(reader.read(4)).getUint32(0);
        _check(length < 1024 * 1024);
        final header = mdictString(reader.read(length), true);
        reader.read(4);
        String attr(String key) =>
            RegExp('$key="([^"]*)"', caseSensitive: false)
                .firstMatch(header)
                ?.group(1)
                ?.toLowerCase() ??
            '';
        final enc = attr('encoding').replaceAll('-', '');
        _check(attr('generatedbyengineversion').startsWith('2.') &&
            ['', 'no', '0', '2'].contains(attr('encrypted')) &&
            (isMedia || ['', 'utf8', 'utf16', 'utf16le'].contains(enc)));
        final wide = isMedia || enc.startsWith('utf16');
        if (!isMedia) utf16 = wide;
        final head = _Cursor(reader.read(40));
        final blocks = head.number(),
            words = head.number(),
            decoded = head.number(),
            packed = head.number(),
            keyBytes = head.number();
        _check(
            blocks > 0 && blocks <= 1000000 && words > 0 && words <= 5000000);
        if (!isMedia) count = words;
        reader.read(4);
        final info = _Cursor(await reader.block(packed, decoded,
            scramble: attr('encrypted') == '2'));
        final keysStart = reader.file.positionSync();
        int last = 0, seen = 0;
        List<int>? term;
        final buffer = BytesBuilder(copy: false);
        void flush(int end) {
          if (term == null) return;
          _check(end >= last && end <= _fileLimit - base);
          final numbers = ByteData(12)
            ..setUint64(0, base + last)
            ..setUint32(8, end - last);
          buffer
            ..add(term)
            ..addByte(0)
            ..add(numbers.buffer.asUint8List());
          if (buffer.length >= 65536) idx.writeFromSync(buffer.takeBytes());
        }

        for (int i = 0; i < blocks; i++) {
          final n = info.number();
          info
            ..skipKey(wide ? 2 : 1)
            ..skipKey(wide ? 2 : 1);
          final keys =
              _Cursor(await reader.block(info.number(), info.number()));
          for (int j = 0; j < n; j++) {
            final offset = keys.number();
            flush(offset);
            final key = keys.key(wide);
            term = utf8.encode(isMedia ? mediaKey(key) : key);
            _check(term.isNotEmpty && term.length <= 1024);
            last = offset;
            seen++;
          }
          _check(keys.pos == keys.data.length &&
              idx.positionSync() <= 256 * 1024 * 1024);
        }
        _check(seen == words &&
            info.pos == info.data.length &&
            reader.file.positionSync() == keysStart + keyBytes);
        final records = _Cursor(reader.read(32));
        final num = records.number();
        _check(num > 0 &&
            num <= 1000000 &&
            records.number() == words &&
            records.number() == num * 16);
        final recordBytes = records.number();
        final sizes = _Cursor(reader.read(num * 16));
        final start = reader.file.positionSync();
        for (int i = 0; i < num; i++) {
          final data = await reader.block(sizes.number(), sizes.number());
          _check(output.positionSync() + data.length <= _fileLimit);
          output.writeFromSync(data);
        }
        _check(reader.file.positionSync() == start + recordBytes);
        flush(output.positionSync() - base);
        idx.writeFromSync(buffer.takeBytes());
      } finally {
        idx.closeSync();
        reader.file.closeSync();
      }
    }
  } finally {
    output.closeSync();
  }
  return (
    index: index,
    data: data,
    synonyms: null,
    info: StarDictInfo(
        title: name,
        wordCount: count,
        indexSize: index.lengthSync(),
        offsetBytes: 8,
        sequence: utf16 ? 'MDX16' : 'MDX8',
        synonymCount: null)
  );
}
