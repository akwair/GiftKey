import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:giftkey/data/giftkey_api.dart';
import 'package:giftkey/domain/agent_models.dart';
import 'package:giftkey/domain/models.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const profile = RecipientProfile(
    relationship: '朋友',
    ageRange: '25-35',
    occasions: ['生日'],
    interests: ['阅读'],
    budgetMin: 100,
    budgetMax: 500,
  );

  test('throws a readable exception when run creation fails', () async {
    final api = GiftKeyApi(
      baseUrl: 'https://giftkey.test',
      client: MockClient(
        (_) async => http.Response.bytes(
          utf8.encode(jsonEncode({'message': '服务暂时不可用'})),
          500,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );

    expect(
      () => api.recommendWithProgress(profile),
      throwsA(
        isA<GiftKeyApiException>().having(
          (error) => error.message,
          'message',
          '服务暂时不可用',
        ),
      ),
    );
  });

  test('uses server progress and parses the completed run result', () async {
    final progress = <RecommendationProgress>[];
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        return http.Response(jsonEncode({'runId': 'run-1'}), 202);
      }
      if (request.url.path.endsWith('/events')) {
        return http.Response.bytes(
          utf8.encode(
            'id: 1\nevent: agent\ndata: {\u0022stage\u0022:\u0022search\u0022,\u0022status\u0022:\u0022running\u0022,\u0022label\u0022:\u0022搜索商品\u0022,\u0022progress\u0022:0.61}\n\n'
            'event: run_completed\ndata: {\u0022runId\u0022:\u0022run-1\u0022,\u0022status\u0022:\u0022completed\u0022}\n\n',
          ),
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      }
      return _jsonResponse(_runView('completed'));
    });
    final api = GiftKeyApi(baseUrl: 'https://giftkey.test', client: client);

    final result = await api.recommendWithProgress(
      profile,
      onProgress: progress.add,
    );

    expect(progress.single.progress, 0.61);
    expect(progress.single.label, '搜索商品');
    expect(result.recommendations, hasLength(3));
    expect(result.dataMode, 'demo');
    expect(result.recommendations.first.bestOffer?.payableCents, 29900);
  });

  test('polls the existing run when the SSE connection fails', () async {
    var createCalls = 0;
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        createCalls += 1;
        return http.Response(jsonEncode({'runId': 'run-recover'}), 202);
      }
      if (request.url.path.endsWith('/events')) {
        return http.Response(
          jsonEncode({'message': 'stream unavailable'}),
          503,
        );
      }
      if (request.method == 'GET' &&
          request.url.path.endsWith('/run-recover')) {
        return _jsonResponse(_runView('degraded', offline: true));
      }
      fail('unexpected fallback request');
    });
    final api = GiftKeyApi(baseUrl: 'https://giftkey.test', client: client);

    final result = await api.recommendWithProgress(profile);

    expect(createCalls, 1);
    expect(result.offline, isTrue);
  });
  test('sends stable device identity through the Agent session flow', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      expect(
        request.headers['x-device-id'],
        '11111111-1111-4111-8111-111111111111',
      );
      if (request.url.path == '/v1/recipients') {
        return _jsonResponse({
          'id': 'recipient-1',
          'displayName': 'Alice',
          'profile': <String, dynamic>{},
        }, 201);
      }
      if (request.url.path == '/v1/agent-sessions') {
        return _jsonResponse({
          'id': 'session-1',
          'recipientId': 'recipient-1',
          'title': 'Advisor',
        }, 201);
      }
      if (request.url.path.endsWith('/messages')) {
        return _jsonResponse({
          'runId': 'run-1',
          'statusUrl': '/v1/agent-runs/run-1',
        }, 202);
      }
      if (request.url.path == '/v1/agent-runs/run-1') {
        return _jsonResponse({
          'status': 'completed',
          'events': [
            {
              'sequence': 1,
              'type': 'plan_created',
              'at': '2026-08-02T00:00:00.000Z',
              'data': {
                'goal': 'Find a grounded gift',
                'steps': [
                  {'id': 'search', 'title': 'Search products'},
                ],
              },
            },
            {
              'sequence': 2,
              'type': 'tool_started',
              'at': '2026-08-02T00:00:01.000Z',
              'data': {'name': 'product.search'},
            },
            {
              'sequence': 3,
              'type': 'tool_completed',
              'at': '2026-08-02T00:00:02.000Z',
              'data': {'name': 'product.search', 'ok': true},
            },
          ],

          'result': {
            'message': 'A grounded answer',
            'memorySuggestions': [
              {
                'kind': 'preference',
                'content': 'Likes coffee',
                'importance': 5,
                'confidence': 0.9,
              },
            ],
            'sources': <Object>[],
          },
        });
      }
      fail('unexpected request: ${request.method} ${request.url.path}');
    });
    final api = GiftKeyApi(
      baseUrl: 'https://giftkey.test',
      client: client,
      deviceIdProvider: () async => '11111111-1111-4111-8111-111111111111',
    );

    final traces = <AgentTraceEvent>[];
    final recipient = await api.createRecipient('Alice');
    final session = await api.createAgentSession(
      recipient.id,
      title: 'Advisor',
    );
    final answer = await api.sendAgentMessage(
      session.id,
      'Help me choose',
      onTrace: traces.add,
    );

    expect(answer.message, 'A grounded answer');
    expect(answer.memorySuggestions.single.content, 'Likes coffee');
    expect(traces.map((event) => event.type), [
      'plan_created',
      'tool_started',
      'tool_completed',
    ]);
    expect(answer.traceEvents, hasLength(3));
    expect(answer.traceEvents[1].toolName, 'product.search');
    expect(requests, hasLength(4));
  });
  test('applies a configurable timeout to story polish requests', () async {
    final api = GiftKeyApi(
      baseUrl: 'https://giftkey.test',
      requestTimeout: const Duration(milliseconds: 5),
      client: MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return _jsonResponse({
          'title': 'Polished title',
          'body': 'Polished body',
        });
      }),
    );

    await expectLater(
      api.polishStory(title: 'Title', body: 'Body'),
      throwsA(isA<TimeoutException>()),
    );
  });
}

Map<String, dynamic> _runView(String status, {bool offline = false}) => {
  'status': status,
  'result': {
    'summary': offline ? '已使用离线方案' : '已完成比价',
    'offline': offline,
    'dataMode': offline ? 'offline' : 'demo',
    'warnings': offline ? ['profile unavailable'] : <String>[],
    'recommendations': [
      for (final id in ['memory-lamp', 'custom-notebook', 'film-camera'])
        {
          'giftId': id,
          'reason': '适合这次送礼',
          'emotionalAngle': '把心意留在日常里',
          'matchScore': 90,
          'riskLevel': 'low',
          'riskNotes': <String>[],
          'offers': offline ? <Object>[] : [_offer(id)],
          if (!offline) 'bestOffer': _offer(id),
        },
    ],
  },
};

Map<String, dynamic> _offer(String id) => {
  'giftId': id,
  'title': '演示商品',
  'source': 'Fictional Market',
  'url': 'https://market.example.invalid/$id',
  'priceCents': 29900,
  'shippingCents': 0,
  'discountCents': 0,
  'payableCents': 29900,
  'isDemo': true,
};

http.Response _jsonResponse(Object body, [int statusCode = 200]) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      statusCode,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
