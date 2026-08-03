import 'dart:convert';

import 'package:giftkey/domain/models.dart';
import 'package:giftkey/domain/agent_models.dart';
import 'package:http/http.dart' as http;

class GiftKeyApiException implements Exception {
  GiftKeyApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

class RecommendationProgress {
  const RecommendationProgress({
    required this.label,
    required this.progress,
    required this.status,
  });

  final String label;
  final double progress;
  final String status;
}

class GiftKeyApi {
  GiftKeyApi({
    required this.baseUrl,
    this.requestTimeout = const Duration(seconds: 120),
    http.Client? client,
    Future<String> Function()? deviceIdProvider,
  }) : _client = client ?? http.Client(),
       _deviceIdProvider = deviceIdProvider ?? (() async => '');

  final String baseUrl;
  final Duration requestTimeout;
  final http.Client _client;
  final Future<String> Function() _deviceIdProvider;

  Future<RecommendationResult> recommendWithProgress(
    RecipientProfile profile, {
    void Function(RecommendationProgress progress)? onProgress,
  }) async {
    final createdResponse = await _client
        .post(
          Uri.parse('$baseUrl/v1/recommendation-runs'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode(profile.toJson()),
        )
        .timeout(requestTimeout);
    final created = jsonDecode(createdResponse.body) as Map<String, dynamic>;
    if (createdResponse.statusCode != 202) {
      throw GiftKeyApiException(created['message'] as String? ?? '推荐任务创建失败');
    }
    final runId = created['runId'] as String;
    try {
      await _listenToRun(
        runId,
        onProgress,
      ).timeout(const Duration(seconds: 90));
    } catch (_) {
      // The run continues on the server; recover by polling the same run id.
    }
    return _fetchRunResult(runId);
  }

  Future<void> _listenToRun(
    String runId,
    void Function(RecommendationProgress progress)? onProgress,
  ) async {
    final request = http.Request(
      'GET',
      Uri.parse('$baseUrl/v1/recommendation-runs/$runId/events'),
    );
    final response = await _client.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GiftKeyApiException('无法连接推荐进度');
    }
    String eventName = '';
    await for (final line
        in response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      if (line.startsWith('event:')) {
        eventName = line.substring(6).trim();
      } else if (line.startsWith('data:')) {
        final data =
            jsonDecode(line.substring(5).trim()) as Map<String, dynamic>;
        if (eventName == 'agent') {
          onProgress?.call(
            RecommendationProgress(
              label: data['label'] as String? ?? '正在整理推荐',
              progress: (data['progress'] as num? ?? 0).toDouble(),
              status: data['status'] as String? ?? 'running',
            ),
          );
        }
      }
    }
  }

  Future<RecommendationResult> _fetchRunResult(String runId) async {
    final deadline = DateTime.now().add(const Duration(seconds: 90));
    while (DateTime.now().isBefore(deadline)) {
      final response = await _client
          .get(Uri.parse('$baseUrl/v1/recommendation-runs/$runId'))
          .timeout(const Duration(seconds: 5));
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw GiftKeyApiException(json['message'] as String? ?? '推荐任务查询失败');
      }
      final status = json['status'] as String?;
      if (status == 'completed' || status == 'degraded') {
        return RecommendationResult.fromJson(
          json['result'] as Map<String, dynamic>,
        );
      }
      if (status == 'failed') {
        throw GiftKeyApiException('推荐任务未能完成');
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    throw GiftKeyApiException('推荐任务等待超时');
  }

  Future<Map<String, String>> _agentHeaders() async {
    final deviceId = await _deviceIdProvider();
    if (deviceId.isEmpty) {
      throw GiftKeyApiException('Device identity is unavailable');
    }
    return {'content-type': 'application/json', 'x-device-id': deviceId};
  }

  Future<AgentRecipient> createRecipient(
    String displayName, {
    Map<String, dynamic> profile = const {},
  }) async {
    final response = await _client.post(
      Uri.parse('$baseUrl/v1/recipients'),
      headers: await _agentHeaders(),
      body: jsonEncode({'displayName': displayName, 'profile': profile}),
    );
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 201) {
      throw GiftKeyApiException(
        json['message'] as String? ?? 'Unable to create recipient',
      );
    }
    return AgentRecipient.fromJson(json);
  }

  Future<List<AgentRecipient>> listRecipients() async {
    final response = await _client.get(
      Uri.parse('$baseUrl/v1/recipients'),
      headers: await _agentHeaders(),
    );
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw GiftKeyApiException(
        json['message'] as String? ?? 'Unable to load recipients',
      );
    }
    return (json['recipients'] as List<dynamic>)
        .map((item) => AgentRecipient.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<AgentSession> createAgentSession(
    String recipientId, {
    String title = 'Gift advisor',
  }) async {
    final response = await _client.post(
      Uri.parse('$baseUrl/v1/agent-sessions'),
      headers: await _agentHeaders(),
      body: jsonEncode({'recipientId': recipientId, 'title': title}),
    );
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 201) {
      throw GiftKeyApiException(
        json['message'] as String? ?? 'Unable to create session',
      );
    }
    return AgentSession.fromJson(json);
  }

  Future<List<AgentSession>> listAgentSessions() async {
    final response = await _client.get(
      Uri.parse('$baseUrl/v1/agent-sessions'),
      headers: await _agentHeaders(),
    );
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw GiftKeyApiException(
        json['message'] as String? ?? 'Unable to load sessions',
      );
    }
    return (json['sessions'] as List<dynamic>)
        .map((item) => AgentSession.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<AgentSession> getAgentSession(String sessionId) async {
    final response = await _client.get(
      Uri.parse('$baseUrl/v1/agent-sessions/$sessionId'),
      headers: await _agentHeaders(),
    );
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw GiftKeyApiException(
        json['message'] as String? ?? 'Unable to load session',
      );
    }
    return AgentSession.fromJson(json);
  }

  Future<AgentAnswer> sendAgentMessage(
    String sessionId,
    String content, {
    void Function(AgentTraceEvent event)? onTrace,
    String? ephemeralImportedText,
    void Function(String label)? onProgress,
  }) async {
    final response = await _client.post(
      Uri.parse('$baseUrl/v1/agent-sessions/$sessionId/messages'),
      headers: await _agentHeaders(),
      body: jsonEncode({
        'content': content,
        if (ephemeralImportedText != null && ephemeralImportedText.isNotEmpty)
          'ephemeralImportedText': ephemeralImportedText,
      }),
    );
    final created = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 202) {
      throw GiftKeyApiException(
        created['message'] as String? ?? 'Unable to start Agent',
      );
    }
    final statusPath = created['statusUrl'] as String;
    final deadline = DateTime.now().add(const Duration(seconds: 90));
    final traceEvents = <AgentTraceEvent>[];
    final seenSequences = <int>{};
    while (DateTime.now().isBefore(deadline)) {
      final statusResponse = await _client.get(
        Uri.parse('$baseUrl$statusPath'),
        headers: await _agentHeaders(),
      );
      final status = jsonDecode(statusResponse.body) as Map<String, dynamic>;
      if (statusResponse.statusCode != 200) {
        throw GiftKeyApiException(
          status['message'] as String? ?? 'Unable to read Agent status',
        );
      }
      for (final rawEvent in status['events'] as List<dynamic>? ?? const []) {
        final event = AgentTraceEvent.fromJson(
          rawEvent as Map<String, dynamic>,
        );
        if (!seenSequences.add(event.sequence)) continue;
        traceEvents.add(event);
        onTrace?.call(event);
        onProgress?.call(event.label);
      }
      if (status['status'] == 'completed') {
        final result = Map<String, dynamic>.from(
          status['result'] as Map<String, dynamic>,
        );
        result['traceEvents'] = traceEvents
            .map(
              (event) => {
                'sequence': event.sequence,
                'type': event.type,
                'at': event.at.toIso8601String(),
                'data': event.data,
              },
            )
            .toList();
        return AgentAnswer.fromJson(result);
      }
      if (status['status'] == 'failed') {
        throw GiftKeyApiException(
          status['error'] as String? ?? 'Agent run failed',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    throw GiftKeyApiException('Agent run timed out');
  }

  Future<AgentMemory> confirmMemory(
    String recipientId,
    MemorySuggestion suggestion,
  ) async {
    final response = await _client.post(
      Uri.parse('$baseUrl/v1/recipients/$recipientId/memories'),
      headers: await _agentHeaders(),
      body: jsonEncode(suggestion.toJson()),
    );
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 201) {
      throw GiftKeyApiException(
        json['message'] as String? ?? 'Unable to save memory',
      );
    }
    return AgentMemory.fromJson(json);
  }

  Future<({String title, String body})> polishStory({
    required String title,
    required String body,
    String tone = '温暖克制',
  }) async {
    final response = await _client
        .post(
          Uri.parse('$baseUrl/v1/story-polish'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'title': title, 'body': body, 'tone': tone}),
        )
        .timeout(requestTimeout);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GiftKeyApiException(json['message'] as String? ?? 'AI 润色暂时不可用');
    }
    return (title: json['title'] as String, body: json['body'] as String);
  }
}
