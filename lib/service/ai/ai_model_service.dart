import 'dart:convert';
import 'package:anx_reader/models/ai_provider.dart';
import 'package:http/http.dart' as http;

Uri openAiApiBaseUrl(String url) {
  final uri = Uri.parse(url.trim());
  var path = uri.path.replaceFirst(RegExp(r'/+$'), '');
  path = path.replaceFirst(RegExp(r'/(responses|chat/completions)$'), '');
  if (path.isEmpty && uri.host == 'api.openai.com') path = '/v1';
  return uri.replace(path: path);
}

// Offline suggestions, never a claim that the account has access.
List<String> modelSuggestions(AiProtocol protocol, String url) {
  final host = Uri.tryParse(url.trim())?.host;
  if (host == 'api.deepseek.com')
    return const ['deepseek-flash', 'deepseek-v4-pro'];
  if (host == 'openrouter.ai') return const ['openrouter/auto'];
  if (host == 'api.x.ai') return const ['grok-4.7'];
  if (host?.endsWith('.aliyuncs.com') == true)
    return const ['qwen3.8-flash', 'qwen3.7-plus', 'qwen4-max'];
  return switch (protocol) {
    AiProtocol.claude => const [
        'claude-sonnet-5-5',
        'claude-haiku-5-5',
        'claude-opus-5-5'
      ],
    AiProtocol.gemini => const [
        'gemini-4-hydrogen',
        'gemini-4-neon',
        'gemini-4-carbon',
        'gemini-3.8-flash'
      ],
    AiProtocol.openaiResponses => const [
        'gpt-6-luna',
        'gpt-6.2-sol',
        'gpt-6.3-astra',
        'gpt-6.1-terra',
        'gpt-5-mini'
      ],
    AiProtocol.openai => const ['gpt-5-mini', 'gpt-5.4-mini', 'gpt-4.1-mini'],
  };
}

Future<List<String>> fetchAiModels({
  required String url,
  required String apiKey,
  AiProtocol protocol = AiProtocol.openai,
  Duration timeout = const Duration(seconds: 10),
  http.Client? client,
}) async {
  final base = openAiApiBaseUrl(url);
  final gemini = protocol == AiProtocol.gemini;
  final claude = protocol == AiProtocol.claude;
  var path = base.path;
  if (gemini) {
    path = path.replaceFirst(RegExp(r'/models(?:/[^/]+)?$'), '');
    if (!RegExp(r'/v\d+(?:beta|alpha)?$').hasMatch(path)) path += '/v1beta';
  } else if (claude) {
    path = path.replaceFirst(RegExp(r'/messages$'), '');
    if (!path.endsWith('/v1')) path += '/v1';
  }
  final headers = gemini
      ? {'x-goog-api-key': apiKey}
      : claude
          ? {'x-api-key': apiKey, 'anthropic-version': '2023-06-01'}
          : {'Authorization': 'Bearer $apiKey'};
  final ids = <String>{};
  final transport = client ?? http.Client();
  try {
    var next = '';
    for (var i = 0; i < 10; i++) {
      final uri = base.replace(path: '$path/models', queryParameters: {
        ...base.queryParameters,
        if (next.isNotEmpty) (gemini ? 'pageToken' : 'after_id'): next,
      });
      final request = http.Request('GET', uri)
        ..followRedirects = false
        ..headers.addAll(headers);
      final response = await transport
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
      if (response.statusCode != 200)
        throw Exception('HTTP ${response.statusCode}');
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final rows = data[gemini ? 'models' : 'data'];
      if (rows is! List) throw const FormatException('Invalid model list');
      for (final row in rows) {
        if (gemini &&
            row is Map &&
            row['supportedGenerationMethods'] is List &&
            !(row['supportedGenerationMethods'] as List)
                .contains('generateContent')) continue;
        final value = row is Map ? row[gemini ? 'name' : 'id'] : row;
        if (value is! String || value.trim().isEmpty) continue;
        ids.add(
            gemini ? value.replaceFirst(RegExp('^models/'), '') : value.trim());
      }
      final token = gemini
          ? data['nextPageToken']
          : claude && data['has_more'] == true
              ? data['last_id']
              : null;
      if (token is! String || token.isEmpty || token == next) break;
      next = token;
    }
    return ids.toList()..sort();
  } finally {
    if (client == null) transport.close();
  }
}
