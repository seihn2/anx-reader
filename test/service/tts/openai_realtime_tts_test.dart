import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:anx_reader/service/tts/openai_realtime_tts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads text only and converts ordered Realtime deltas to WAV', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final request = server.first.then((request) async {
      expect(request.headers.value('authorization'), 'Bearer test-key');
      expect(request.uri.queryParameters['model'], 'gpt-realtime-2.1-mini');
      final socket = await WebSocketTransformer.upgrade(request);
      socket.add(jsonEncode({'type': 'session.created'}));
      await for (final event in socket) {
        final decoded = jsonDecode(event as String) as Map<String, dynamic>;
        expect(decoded['type'], 'response.create');
        final response = decoded['response'] as Map<String, dynamic>;
        expect(response['output_modalities'], ['audio']);
        expect(response['audio']['output']['voice'], 'alloy');
        expect(response['input'][0]['content'], [
          {'type': 'input_text', 'text': '雨がやんだら。'},
        ]);
        for (final bytes in [
          [0, 1],
          [2, 3, 4, 5],
        ]) {
          socket.add(jsonEncode({
            'type': 'response.output_audio.delta',
            'delta': base64Encode(bytes),
          }));
        }
        socket.add(jsonEncode({
          'type': 'response.done',
          'response': {'status': 'completed'},
        }));
      }
    });

    final audio = await synthesizeOpenAiRealtimeSpeech(
      endpoint: Uri.parse('ws://127.0.0.1:${server.port}/v1/realtime'),
      apiKey: 'test-key',
      model: 'gpt-realtime-2.1-mini',
      voice: 'alloy',
      text: '雨がやんだら。',
      instructions: '',
    );
    await request;

    final header = ByteData.sublistView(audio);
    expect(ascii.decode(audio.take(4).toList()), 'RIFF');
    expect(ascii.decode(audio.sublist(8, 12)), 'WAVE');
    expect(header.getUint32(24, Endian.little), 24000);
    expect(header.getUint32(40, Endian.little), 6);
    expect(audio.sublist(44), [0, 1, 2, 3, 4, 5]);
  });
}

