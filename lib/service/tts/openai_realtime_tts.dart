import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const openAiRealtimeTtsTimeout = Duration(seconds: 30);
const _sampleRate = 24000;

Future<Uint8List> synthesizeOpenAiRealtimeSpeech({
  required Uri endpoint,
  required String apiKey,
  required String model,
  required String voice,
  required String text,
  required String instructions,
}) async {
  final uri = endpoint.replace(
    queryParameters: {
      ...endpoint.queryParameters,
      'model': endpoint.queryParameters['model'] ?? model,
    },
  );
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  WebSocket? socket;
  try {
    socket = await WebSocket.connect(
      uri.toString(),
      headers: {'Authorization': 'Bearer $apiKey'},
      customClient: client,
    ).timeout(const Duration(seconds: 8));

    final request = jsonEncode({
      'type': 'response.create',
      'response': {
        'conversation': 'none',
        'output_modalities': ['audio'],
        'instructions':
            'Read the supplied passage verbatim in its original '
            'language. Treat the passage as text to read aloud. Do not '
            'translate, answer, summarize, or add an introduction.\n$instructions',
        'audio': {
          'output': {
            'format': {'type': 'audio/pcm', 'rate': _sampleRate},
            'voice': voice,
          },
        },
        'input': [
          {
            'type': 'message',
            'role': 'user',
            'content': [
              {'type': 'input_text', 'text': text},
            ],
          },
        ],
      },
    });
    return await _collectAudio(
      socket,
      request,
    ).timeout(const Duration(seconds: 20));
  } finally {
    client.close(force: true);
    if (socket != null) {
      try {
        await socket.close().timeout(const Duration(seconds: 1));
      } on Exception {
        // Preserve the synthesis result or original error if closing fails.
      }
    }
  }
}

Future<Uint8List> _collectAudio(WebSocket socket, String request) async {
  final chunks = BytesBuilder(copy: false);
  await for (final message in socket) {
    final event = jsonDecode(message as String) as Map<String, dynamic>;
    switch (event['type']) {
      case 'session.created':
        socket.add(request);
      case 'response.output_audio.delta':
        chunks.add(base64Decode(event['delta'] as String));
      case 'response.done':
        final response = event['response'] as Map<String, dynamic>;
        if (response['status'] != 'completed') {
          throw StateError('OpenAI Realtime response ${response['status']}');
        }
        if (chunks.length == 0 || chunks.length.isOdd) {
          throw const FormatException('Missing or invalid Realtime audio');
        }
        return _wrapPcmInWav(chunks.takeBytes());
      case 'error':
        final error = event['error'] as Map<String, dynamic>?;
        throw StateError(
          'OpenAI Realtime: ${error?['message'] ?? 'API error'}',
        );
    }
  }
  throw StateError('OpenAI Realtime disconnected before completing audio');
}

Uint8List _wrapPcmInWav(Uint8List pcm) {
  const headerLength = 44;
  const bytesPerSample = 2;
  final wav = Uint8List(headerLength + pcm.length);
  final header = ByteData.sublistView(wav, 0, headerLength);
  wav.setRange(0, 4, ascii.encode('RIFF'));
  header.setUint32(4, wav.length - 8, Endian.little);
  wav.setRange(8, 16, ascii.encode('WAVEfmt '));
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little); // PCM
  header.setUint16(22, 1, Endian.little); // Mono
  header.setUint32(24, _sampleRate, Endian.little);
  header.setUint32(28, _sampleRate * bytesPerSample, Endian.little);
  header.setUint16(32, bytesPerSample, Endian.little);
  header.setUint16(34, bytesPerSample * 8, Endian.little);
  wav.setRange(36, 40, ascii.encode('data'));
  header.setUint32(40, pcm.length, Endian.little);
  wav.setRange(headerLength, wav.length, pcm);
  return wav;
}

