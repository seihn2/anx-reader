import 'dart:convert';
import 'dart:io';

import 'package:anx_reader/models/ai_provider.dart';
import 'package:anx_reader/service/ai/langchain_ai_config.dart';
import 'package:anx_reader/service/ai/langchain_registry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:langchain_core/chat_models.dart';
import 'package:langchain_core/prompts.dart';

void main() {
  test('Responses providers stream from /responses using local chat history',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final request = server.first.then((request) async {
      expect(request.method, 'POST');
      expect(request.uri.path, '/proxy/openai/v1/responses');
      expect(request.headers.value('authorization'), 'Bearer test-key');
      final body = jsonDecode(await utf8.decoder.bind(request).join())
          as Map<String, dynamic>;
      expect(body['model'], 'test-model');
      expect(body['stream'], isTrue);
      expect(body['store'], isFalse);
      expect(body['input'].toString(), contains('explain the passage'));

      const item = {
        'id': 'msg_1',
        'type': 'message',
        'role': 'assistant',
        'status': 'completed',
        'content': [
          {'type': 'output_text', 'text': 'Test answer', 'annotations': []},
        ],
      };
      const response = {
        'id': 'resp_1',
        'object': 'response',
        'created_at': 0,
        'status': 'completed',
        'model': 'test-model',
        'output': [item],
      };
      final output = request.response;
      output.headers.contentType = ContentType('text', 'event-stream');
      final events = [
        {
          'type': 'response.created',
          'sequence_number': 0,
          'response': {...response, 'status': 'in_progress', 'output': []},
        },
        {
          'type': 'response.output_text.delta',
          'sequence_number': 1,
          'item_id': 'msg_1',
          'output_index': 0,
          'content_index': 0,
          'delta': 'Test ',
        },
        {
          'type': 'response.output_text.delta',
          'sequence_number': 2,
          'item_id': 'msg_1',
          'output_index': 0,
          'content_index': 0,
          'delta': 'answer',
        },
        {
          'type': 'response.completed',
          'sequence_number': 3,
          'response': response,
        },
      ];
      for (final event in events) {
        output.write('event: ${event['type']}\ndata: ${jsonEncode(event)}\n\n');
      }
      await output.close();
    });

    final config = LangchainAiConfig.fromProvider(
      providerId: 'test-responses',
      model: 'test-model',
      apiKey: 'test-key',
      url: 'http://127.0.0.1:${server.port}/proxy/openai/v1/responses/',
      useResponses: true,
    );
    final model = const LangchainAiRegistry(null)
        .resolveByProtocol(AiProtocol.openaiResponses, config)
        .model;
    addTearDown(model.close);
    final answer = await model
        .stream(PromptValue.chat([ChatMessage.humanText('explain the passage')]))
        .map((chunk) => chunk.output.content)
        .join();
    await request;
    expect(answer, 'Test answer');
  });
}

