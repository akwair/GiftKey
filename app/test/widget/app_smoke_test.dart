import 'package:flutter_test/flutter_test.dart';
import 'package:giftkey/app.dart';
import 'package:giftkey/data/giftkey_api.dart';
import 'package:giftkey/data/local_repository.dart';
import 'package:giftkey/domain/models.dart';
import 'package:giftkey/domain/agent_models.dart';
import 'package:flutter/material.dart';

class _FakeApi extends GiftKeyApi {
  _FakeApi() : super(baseUrl: 'https://giftkey.test');

  @override
  Future<RecommendationResult> recommendWithProgress(
    RecipientProfile profile, {
    void Function(RecommendationProgress progress)? onProgress,
  }) async => const RecommendationResult(
    summary: '测试离线推荐',
    offline: true,
    recommendations: [
      GiftRecommendation(
        giftId: 'memory-lamp',
        reason: '温暖日常',
        emotionalAngle: '每天亮起的陪伴',
        matchScore: 96,
      ),
      GiftRecommendation(
        giftId: 'custom-notebook',
        reason: '记录共同生活',
        emotionalAngle: '写下未来',
        matchScore: 91,
      ),
      GiftRecommendation(
        giftId: 'film-camera',
        reason: '制造新回忆',
        emotionalAngle: '拍下下一段故事',
        matchScore: 88,
      ),
    ],
  );
  @override
  Future<List<AgentRecipient>> listRecipients() async => const [];
}

class _FailingRecipientApi extends _FakeApi {
  @override
  Future<AgentRecipient> createRecipient(
    String displayName, {
    Map<String, dynamic> profile = const {},
  }) async => throw GiftKeyApiException('network unavailable');
}

class _AdvisorApi extends _FakeApi {
  static const recipient = AgentRecipient(
    id: 'recipient-1',
    displayName: '\u5c0f\u660e',
    profile: {},
  );
  static const session = AgentSession(
    id: 'session-1',
    recipientId: 'recipient-1',
    title: '\u751f\u65e5\u793c\u7269',
  );

  @override
  Future<List<AgentRecipient>> listRecipients() async => const [recipient];

  @override
  Future<List<AgentSession>> listAgentSessions() async => const [];

  @override
  Future<AgentSession> createAgentSession(
    String recipientId, {
    String title = 'Gift advisor',
  }) async => session;

  @override
  Future<AgentAnswer> sendAgentMessage(
    String sessionId,
    String content, {
    void Function(AgentTraceEvent event)? onTrace,
    String? ephemeralImportedText,
    void Function(String label)? onProgress,
  }) async {
    final started = AgentTraceEvent(
      sequence: 1,
      type: 'tool_started',
      at: DateTime(2026),
      data: const {
        'name': 'product.search',
        'arguments': {
          'query': '\u5c0f\u7c73\u624b\u73af 9 \u5b98\u65b9\u8d2d\u4e70',
        },
      },
    );
    final trace = AgentTraceEvent(
      sequence: 2,
      type: 'tool_completed',
      at: DateTime(2026),
      data: const {
        'name': 'product.search',
        'ok': true,
        'durationMs': 128,
        'result': {
          'resultCount': 5,
          'pricedResults': 4,
          'sources': ['mi.com', 'jd.com'],
        },
      },
    );
    final completed = AgentTraceEvent(
      sequence: 3,
      type: 'run_completed',
      at: DateTime(2026),
      data: const {},
    );
    onTrace?.call(started);
    onTrace?.call(trace);
    onTrace?.call(completed);
    return AgentAnswer(
      message:
          '## \u5177\u4f53\u63a8\u8350\n\n- **\u5c0f\u7c73\u624b\u73af 9**\uff1a\u9002\u5408\u65e5\u5e38\u8fd0\u52a8\u8bb0\u5f55\u3002',
      sources: const [
        AgentSource(
          title: '\u5c0f\u7c73\u624b\u73af 9 \u5546\u54c1\u9875',
          url: 'https://shop.example.com/xiaomi-band-9',
        ),
      ],
      traceEvents: [started, trace, completed],
    );
  }

  @override
  Future<AgentSession> getAgentSession(String sessionId) async =>
      throw GiftKeyApiException('detail unavailable');
}

void main() {
  testWidgets('opens on the gift clue home screen', (tester) async {
    await tester.pumpWidget(
      GiftKeyApp(
        api: _FakeApi(),
        repository: JsonLocalRepository(MemoryKeyValueStore()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('为重要的人'), findsOneWidget);
    expect(find.text('1/5'), findsOneWidget);
    expect(find.text('首页'), findsOneWidget);
    expect(find.text('发现'), findsOneWidget);
    expect(find.text('个人'), findsOneWidget);
  });

  testWidgets('switches between discover and profile tabs', (tester) async {
    await tester.pumpWidget(const GiftKeyApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('发现'));
    await tester.pumpAndSettle();
    expect(find.text('把心意说成故事'), findsOneWidget);

    await tester.tap(find.text('个人'));
    await tester.pumpAndSettle();
    expect(find.text('认真挑礼物的人'), findsOneWidget);
  });
  testWidgets('opens the conversational advisor tab', (tester) async {
    await tester.pumpWidget(
      GiftKeyApp(
        api: _FakeApi(),
        repository: JsonLocalRepository(MemoryKeyValueStore()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('\u987e\u95ee'));
    await tester.pumpAndSettle();

    expect(find.text('\u793c\u7269\u987e\u95ee'), findsOneWidget);
    expect(find.text('\u521b\u5efa\u6536\u793c\u4eba'), findsOneWidget);
  });

  testWidgets('shows a visible error when recipient creation fails', (
    tester,
  ) async {
    await tester.pumpWidget(
      GiftKeyApp(
        api: _FailingRecipientApi(),
        repository: JsonLocalRepository(MemoryKeyValueStore()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('\u987e\u95ee'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('\u521b\u5efa\u6536\u793c\u4eba'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '\u5c0f\u660e');
    await tester.tap(find.text('\u521b\u5efa').last);
    await tester.pumpAndSettle();

    expect(
      find.text(
        '\u521b\u5efa\u5931\u8d25\uff0c\u8bf7\u68c0\u67e5\u7f51\u7edc\u540e\u91cd\u8bd5',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'renders advisor Markdown, tool trace, and concrete product link',
    (tester) async {
      await tester.pumpWidget(
        GiftKeyApp(
          api: _AdvisorApi(),
          repository: JsonLocalRepository(MemoryKeyValueStore()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('\u987e\u95ee'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        '\u9001\u5c0f\u660e\u7684\u751f\u65e5\u793c\u7269',
      );
      await tester.tap(find.byTooltip('\u53d1\u9001'));
      await tester.pumpAndSettle();

      expect(find.text('\u5177\u4f53\u63a8\u8350'), findsOneWidget);
      expect(find.textContaining('##'), findsNothing);
      expect(find.text('\u6267\u884c\u8bb0\u5f55'), findsOneWidget);
      expect(
        find.text('\u5c0f\u7c73\u624b\u73af 9 \u5546\u54c1\u9875'),
        findsOneWidget,
      );
      expect(
        find.text('https://shop.example.com/xiaomi-band-9'),
        findsOneWidget,
      );
      await tester.tap(find.text('\u6267\u884c\u8bb0\u5f55'));
      await tester.pumpAndSettle();
      expect(find.textContaining('\u5546\u54c1\u641c\u7d22'), findsWidgets);
      expect(
        find.textContaining(
          '\u5c0f\u7c73\u624b\u73af 9 \u5b98\u65b9\u8d2d\u4e70',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('\u8fd4\u56de 5 \u6761'), findsOneWidget);
      expect(find.textContaining('mi.com'), findsOneWidget);
    },
  );

  testWidgets('keeps the mobile app surface readable on wide screens', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const GiftKeyApp());
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byType(Scaffold).first).width,
      lessThanOrEqualTo(480),
    );
  });

  testWidgets('completes gift clues and opens a recommendation result', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      GiftKeyApp(
        api: _FakeApi(),
        repository: JsonLocalRepository(MemoryKeyValueStore()),
      ),
    );
    await tester.pumpAndSettle();

    for (final label in ['伴侣', '25-35', '生日', '阅读']) {
      await tester.ensureVisible(find.text(label).first);
      await tester.tap(find.text(label).first);
      await tester.pump();
    }
    expect(find.text('生成 3 份专属推荐'), findsOneWidget);

    await tester.ensureVisible(find.text('生成 3 份专属推荐'));
    await tester.tap(find.text('生成 3 份专属推荐'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(find.text('AI 推荐结果'), findsOneWidget);
    expect(find.text('离线演示推荐'), findsOneWidget);
    expect(find.text('\u7ee7\u7eed\u95ee\u987e\u95ee'), findsOneWidget);
  });
}
