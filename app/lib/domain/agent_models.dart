class AgentRecipient {
  const AgentRecipient({
    required this.id,
    required this.displayName,
    required this.profile,
  });
  final String id;
  final String displayName;
  final Map<String, dynamic> profile;

  factory AgentRecipient.fromJson(Map<String, dynamic> json) => AgentRecipient(
    id: json['id'] as String,
    displayName: json['displayName'] as String,
    profile: Map<String, dynamic>.from(json['profile'] as Map? ?? const {}),
  );
}

class AgentSession {
  const AgentSession({
    required this.id,
    required this.recipientId,
    required this.title,
    this.messages = const [],
  });
  final String id;
  final String recipientId;
  final String title;
  final List<AgentMessage> messages;

  factory AgentSession.fromJson(Map<String, dynamic> json) => AgentSession(
    id: json['id'] as String,
    recipientId: json['recipientId'] as String,
    title: json['title'] as String,
    messages: (json['messages'] as List<dynamic>? ?? const [])
        .map((item) => AgentMessage.fromJson(item as Map<String, dynamic>))
        .toList(),
  );
}

class AgentMessage {
  const AgentMessage({
    required this.id,
    required this.role,
    required this.content,
  });
  final String id;
  final String role;
  final String content;

  factory AgentMessage.fromJson(Map<String, dynamic> json) => AgentMessage(
    id: json['id'] as String? ?? '',
    role: json['role'] as String,
    content: json['content'] as String,
  );
}

class MemorySuggestion {
  const MemorySuggestion({
    required this.kind,
    required this.content,
    required this.importance,
    required this.confidence,
  });
  final String kind;
  final String content;
  final int importance;
  final double confidence;

  factory MemorySuggestion.fromJson(Map<String, dynamic> json) =>
      MemorySuggestion(
        kind: json['kind'] as String,
        content: json['content'] as String,
        importance: (json['importance'] as num).toInt(),
        confidence: (json['confidence'] as num).toDouble(),
      );

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'content': content,
    'importance': importance,
    'confidence': confidence,
  };
}

class AgentSource {
  const AgentSource({required this.title, required this.url});
  final String title;
  final String url;

  factory AgentSource.fromJson(Map<String, dynamic> json) =>
      AgentSource(title: json['title'] as String, url: json['url'] as String);
}

class AgentTraceEvent {
  const AgentTraceEvent({
    required this.sequence,
    required this.type,
    required this.at,
    required this.data,
  });
  final int sequence;
  final String type;
  final DateTime at;
  final Map<String, dynamic> data;

  factory AgentTraceEvent.fromJson(Map<String, dynamic> json) =>
      AgentTraceEvent(
        sequence: (json['sequence'] as num? ?? 0).toInt(),
        type: json['type'] as String? ?? 'unknown',
        at: DateTime.tryParse(json['at'] as String? ?? '') ?? DateTime(1970),
        data: Map<String, dynamic>.from(json['data'] as Map? ?? const {}),
      );

  String? get toolName => data['name'] as String?;

  String get label {
    switch (type) {
      case 'run_started':
        return '\u5f00\u59cb\u5206\u6790\u8bf7\u6c42';
      case 'context_ready':
        return '\u5df2\u6574\u7406\u5bf9\u8bdd\u4e0e\u957f\u671f\u8bb0\u5fc6';
      case 'plan_created':
        final steps = data['steps'] as List<dynamic>? ?? const [];
        return '\u5df2\u5236\u5b9a ${steps.length} \u6b65\u6267\u884c\u8ba1\u5212';
      case 'model_turn_started':
        return '\u6b63\u5728\u8bc4\u4f30\u4e0b\u4e00\u6b65\u64cd\u4f5c';
      case 'model_turn_completed':
        final tools = (data['requestedTools'] as List<dynamic>? ?? const [])
            .map((item) => toolDisplayName(item.toString()))
            .join('\u3001');
        return tools.isEmpty
            ? '\u5df2\u5b8c\u6210\u672c\u8f6e\u8bc4\u4f30'
            : '\u51b3\u5b9a\u8c03\u7528\uff1a$tools';
      case 'tool_started':
        return '\u8c03\u7528${toolDisplayName(toolName ?? '')}';
      case 'tool_completed':
        return '${toolDisplayName(toolName ?? '')}${data['ok'] == true ? '\u5b8c\u6210' : '\u5931\u8d25'}';
      case 'run_replanned':
        return '\u5df2\u6839\u636e\u5de5\u5177\u7ed3\u679c\u8c03\u6574\u8ba1\u5212';
      case 'run_completed':
        return '\u63a8\u8350\u4e0e\u6765\u6e90\u6838\u9a8c\u5b8c\u6210';
      case 'run_failed':
        return '\u6267\u884c\u672a\u5b8c\u6210';
      default:
        return type;
    }
  }

  static String toolDisplayName(String name) => switch (name) {
    'product.search' => '\u5546\u54c1\u641c\u7d22',
    'risk.review' => '\u98ce\u9669\u5ba1\u67e5',
    'budget.check' => '\u9884\u7b97\u68c0\u67e5',
    'offer.compare' => '\u62a5\u4ef7\u6bd4\u8f83',
    'memory.search' => '\u8bb0\u5fc6\u68c0\u7d22',
    'memory.propose' => '\u8bb0\u5fc6\u63d0\u8bae',
    'catalog.lookup' => '\u79bb\u7ebf\u76ee\u5f55',
    _ => name.isEmpty ? '\u5de5\u5177' : name,
  };
}

class AgentAnswer {
  const AgentAnswer({
    required this.message,
    this.memorySuggestions = const [],
    this.sources = const [],
    this.traceEvents = const [],
  });
  final String message;
  final List<MemorySuggestion> memorySuggestions;
  final List<AgentSource> sources;
  final List<AgentTraceEvent> traceEvents;

  factory AgentAnswer.fromJson(Map<String, dynamic> json) => AgentAnswer(
    message: json['message'] as String,
    memorySuggestions: (json['memorySuggestions'] as List<dynamic>? ?? const [])
        .map((item) => MemorySuggestion.fromJson(item as Map<String, dynamic>))
        .toList(),
    sources: (json['sources'] as List<dynamic>? ?? const [])
        .map((item) => AgentSource.fromJson(item as Map<String, dynamic>))
        .toList(),
    traceEvents: (json['traceEvents'] as List<dynamic>? ?? const [])
        .map((item) => AgentTraceEvent.fromJson(item as Map<String, dynamic>))
        .toList(),
  );
}

class AgentMemory {
  const AgentMemory({required this.id, required this.suggestion});
  final String id;
  final MemorySuggestion suggestion;

  factory AgentMemory.fromJson(Map<String, dynamic> json) => AgentMemory(
    id: json['id'] as String,
    suggestion: MemorySuggestion.fromJson(json),
  );
}
