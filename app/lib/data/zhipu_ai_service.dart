import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class ZhipuGiftRecommendation {
  const ZhipuGiftRecommendation({
    required this.name,
    required this.emoji,
    required this.price,
    required this.tags,
    required this.reason,
  });

  final String name;
  final String emoji;
  final String price;
  final List<String> tags;
  final String reason;

  factory ZhipuGiftRecommendation.fromJson(Map<String, dynamic> json) =>
      ZhipuGiftRecommendation(
        name: json['name'] as String? ?? '',
        emoji: json['emoji'] as String? ?? '🎁',
        price: json['price'] as String? ?? '',
        tags: List<String>.from(json['tags'] as List<dynamic>? ?? const []),
        reason: json['reason'] as String? ?? '',
      );
}

class ZhipuAiException implements Exception {
  ZhipuAiException(this.message);
  final String message;

  @override
  String toString() => message;
}

class NeedsMoreInfoException extends ZhipuAiException {
  NeedsMoreInfoException(this.question) : super(question);
  final String question;
}

class ZhipuAiService {
  ZhipuAiService({
    required String apiKey,
    http.Client? client,
    Duration timeout = const Duration(seconds: 45),
  })  : _apiKey = apiKey,
        _client = client ?? http.Client(),
        _timeout = timeout;

  static const _endpoint =
      'https://api.z.ai/api/paas/v4/chat/completions';
  static const _model = 'glm-4-flash-250414';

  final String _apiKey;
  final http.Client _client;
  final Duration _timeout;

  Future<List<ZhipuGiftRecommendation>> recommendGifts({
    required String relationship,
    required String age,
    required String occasion,
    required String budget,
    String userDescription = '',
  }) async {
    if (_apiKey.isEmpty) {
      throw ZhipuAiException('缺少智谱 AI API Key，请通过 --dart-define=ZHIPU_API_KEY=xxx 传入');
    }

    final prompt = _buildPrompt(
      relationship: relationship,
      age: age,
      occasion: occasion,
      budget: budget,
      userDescription: userDescription,
    );

    final body = jsonEncode({
      'model': _model,
      'messages': [
        {
          'role': 'system',
          'content': '你是一个擅长中文送礼推荐的 AI 助手。你必须只返回严格 JSON，不要返回 Markdown，不要返回解释文字。',
        },
        {'role': 'user', 'content': prompt},
      ],
      'temperature': 0.75,
      'top_p': 0.8,
    });

    final response = await _client
        .post(
          Uri.parse(_endpoint),
          headers: {
            'Authorization': 'Bearer $_apiKey',
            'Content-Type': 'application/json',
          },
          body: body,
        )
        .timeout(_timeout);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      debugPrint('[ZhipuAiService] HTTP ${response.statusCode} response body:\n${response.body}');
      throw ZhipuAiException(
        '智谱 AI 请求失败，状态码：${response.statusCode}',
      );
    }

    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final choices = json['choices'] as List<dynamic>?;
    if (choices == null || choices.isEmpty) {
      throw ZhipuAiException('智谱 AI 返回格式异常：无 choices');
    }

    final message =
        (choices.first as Map<String, dynamic>)['message'] as Map<String, dynamic>?;
    final content = message?['content'] as String?;
    if (content == null || content.trim().isEmpty) {
      throw ZhipuAiException('智谱 AI 没有返回推荐内容');
    }

    return _parseRecommendations(content);
  }

  List<ZhipuGiftRecommendation> _parseRecommendations(String raw) {
    final cleaned = _stripMarkdownFence(raw.trim());
    final data = jsonDecode(cleaned) as Map<String, dynamic>;

    if (data['needs_more_info'] == true) {
      throw NeedsMoreInfoException(
        data['question'] as String? ?? '请再补充一下 TA 的兴趣、风格或不喜欢的东西。',
      );
    }

    final gifts = data['gifts'] as List<dynamic>?;
    if (gifts == null || gifts.isEmpty) {
      throw ZhipuAiException('智谱 AI 返回了空的推荐列表');
    }

    return gifts
        .map((item) =>
            ZhipuGiftRecommendation.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  String _stripMarkdownFence(String content) {
    var s = content;
    if (s.startsWith('```json')) {
      s = s.substring(7);
    } else if (s.startsWith('```')) {
      s = s.substring(3);
    }
    if (s.endsWith('```')) {
      s = s.substring(0, s.length - 3);
    }
    return s.trim();
  }

  String _buildPrompt({
    required String relationship,
    required String age,
    required String occasion,
    required String budget,
    required String userDescription,
  }) {
    final desc = userDescription.trim().isEmpty ? '用户暂未填写额外描述' : userDescription.trim();
    return '''
你要根据用户输入，推荐 3 个具体的、市面上能买到的礼物商品。

用户输入：
关系：$relationship
年龄：$age
场合：$occasion
预算：$budget
用户描述：$desc

核心要求：
1. 不要推荐模糊品类，例如不要只写"香薰蜡烛礼盒""机械键盘""护肤套装"。
2. name 必须写成具体品牌 + 具体商品名，例如"祖玛珑蓝风铃香薰蜡烛""戴森 Supersonic HD15 吹风机""Lamy 凌美 2000 钢笔"。
3. price 必须尽量给出接近市面常见售价的人民币价格或区间，例如"¥660""¥399-499"。
4. 推荐必须尽量符合预算。如果真实商品通常明显超预算，请换一个更符合预算的具体商品。
5. 如果不确定最新价格，可以写合理估算区间，但仍然必须是具体商品，不要退回到品类。
6. 每个 reason 要解释为什么这个具体商品适合该关系、年龄、场合和用户描述。

如果用户描述太少，导致无法判断 TA 的偏好、风格或禁忌，不要硬给泛泛推荐。请返回追问 JSON：
{
  "needs_more_info": true,
  "question": "一个简短的问题，询问用户补充 TA 的兴趣、风格、生活习惯或不喜欢的东西"
}

如果信息足够，请只返回严格 JSON，格式必须完全符合：
{
  "needs_more_info": false,
  "gifts": [
    {
      "name": "品牌 + 具体商品名，例如 祖玛珑蓝风铃香薰蜡烛",
      "emoji": "一个能代表该礼物的 emoji",
      "price": "人民币价格或区间，例如 ¥660 或 ¥300-500",
      "tags": ["适合标签1", "适合标签2"],
      "reason": "AI推荐理由，控制在 50 到 90 个中文字符"
    }
  ]
}

输出规则：
1. gifts 数组必须有 3 个具体商品。
2. name、emoji、price、tags、reason 都不能为空。
3. tags 每个礼物给 2 到 3 个。
4. 不要包含 Markdown 代码块。
5. 不要输出 JSON 以外的任何文字。
''';
  }
}
