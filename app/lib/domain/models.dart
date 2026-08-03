import 'dart:math' as math;

class RecipientProfile {
  const RecipientProfile({
    this.relationship = '',
    this.ageRange = '',
    this.occasions = const [],
    this.interests = const [],
    this.budgetMin = 0,
    this.budgetMax = 0,
    this.freeText = '',
    this.importedText = '',
  });

  final String relationship;
  final String ageRange;
  final List<String> occasions;
  final List<String> interests;
  final int budgetMin;
  final int budgetMax;
  final String freeText;
  final String importedText;

  int get completedClues => [
    relationship.isNotEmpty,
    ageRange.isNotEmpty,
    occasions.isNotEmpty,
    interests.isNotEmpty,
    budgetMax > 0,
  ].where((complete) => complete).length;

  double get progress => completedClues / 5;
  bool get canRecommend => completedClues == 5 && budgetMax >= budgetMin;

  String? get validationMessage {
    if (budgetMax > 0 && budgetMax < budgetMin) {
      return '预算上限不能低于下限';
    }
    if (completedClues < 5) {
      return '再补充 ${5 - completedClues} 条线索即可生成推荐';
    }
    return null;
  }

  RecipientProfile copyWith({
    String? relationship,
    String? ageRange,
    List<String>? occasions,
    List<String>? interests,
    int? budgetMin,
    int? budgetMax,
    String? freeText,
    String? importedText,
  }) {
    final nextImportedText = importedText ?? this.importedText;
    return RecipientProfile(
      relationship: relationship ?? this.relationship,
      ageRange: ageRange ?? this.ageRange,
      occasions: occasions ?? this.occasions,
      interests: interests ?? this.interests,
      budgetMin: budgetMin ?? this.budgetMin,
      budgetMax: budgetMax ?? this.budgetMax,
      freeText: freeText ?? this.freeText,
      importedText: nextImportedText.substring(
        0,
        math.min(20000, nextImportedText.length),
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'relationship': relationship,
    'ageRange': ageRange,
    'occasions': occasions,
    'interests': interests,
    'budgetMin': budgetMin,
    'budgetMax': budgetMax,
    'freeText': freeText,
    'importedText': importedText,
  };
}

class ProductOffer {
  const ProductOffer({
    required this.giftId,
    required this.title,
    required this.source,
    required this.url,
    required this.priceCents,
    required this.shippingCents,
    required this.discountCents,
    required this.payableCents,
    required this.isDemo,
  });

  final String giftId;
  final String title;
  final String source;
  final String url;
  final int priceCents;
  final int shippingCents;
  final int discountCents;
  final int payableCents;
  final bool isDemo;

  factory ProductOffer.fromJson(Map<String, dynamic> json) => ProductOffer(
    giftId: json['giftId'] as String,
    title: json['title'] as String,
    source: json['source'] as String,
    url: json['url'] as String,
    priceCents: json['priceCents'] as int,
    shippingCents: json['shippingCents'] as int,
    discountCents: json['discountCents'] as int,
    payableCents: json['payableCents'] as int,
    isDemo: json['isDemo'] as bool? ?? false,
  );

  String get payableLabel => '¥${(payableCents / 100).toStringAsFixed(2)}';
}

class GiftRecommendation {
  const GiftRecommendation({
    required this.giftId,
    required this.reason,
    required this.emotionalAngle,
    required this.matchScore,
    this.offers = const [],
    this.bestOffer,
    this.riskLevel = 'low',
    this.riskNotes = const [],
  });

  final String giftId;
  final String reason;
  final String emotionalAngle;
  final int matchScore;
  final List<ProductOffer> offers;
  final ProductOffer? bestOffer;
  final String riskLevel;
  final List<String> riskNotes;

  factory GiftRecommendation.fromJson(Map<String, dynamic> json) {
    final offers = (json['offers'] as List<dynamic>? ?? const [])
        .map((item) => ProductOffer.fromJson(item as Map<String, dynamic>))
        .toList();
    return GiftRecommendation(
      giftId: json['giftId'] as String,
      reason: json['reason'] as String,
      emotionalAngle: json['emotionalAngle'] as String,
      matchScore: json['matchScore'] as int,
      offers: offers,
      bestOffer: json['bestOffer'] == null
          ? (offers.isEmpty ? null : offers.first)
          : ProductOffer.fromJson(json['bestOffer'] as Map<String, dynamic>),
      riskLevel: json['riskLevel'] as String? ?? 'low',
      riskNotes: List<String>.from(
        json['riskNotes'] as List<dynamic>? ?? const [],
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'giftId': giftId,
    'reason': reason,
    'emotionalAngle': emotionalAngle,
    'matchScore': matchScore,
  };
}

class RecommendationResult {
  const RecommendationResult({
    required this.summary,
    required this.recommendations,
    required this.offline,
    this.dataMode = 'offline',
    this.warnings = const [],
  });

  final String summary;
  final List<GiftRecommendation> recommendations;
  final bool offline;
  final String dataMode;
  final List<String> warnings;

  bool get usesDemoData => dataMode == 'demo' || dataMode == 'mixed';

  factory RecommendationResult.fromJson(Map<String, dynamic> json) =>
      RecommendationResult(
        summary: json['summary'] as String,
        offline: json['offline'] as bool? ?? false,
        dataMode:
            json['dataMode'] as String? ??
            ((json['offline'] as bool? ?? false) ? 'offline' : 'live'),
        warnings: List<String>.from(
          json['warnings'] as List<dynamic>? ?? const [],
        ),
        recommendations: (json['recommendations'] as List<dynamic>)
            .map(
              (item) =>
                  GiftRecommendation.fromJson(item as Map<String, dynamic>),
            )
            .toList(),
      );
}

class Gift {
  const Gift({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.priceLabel,
    required this.emoji,
    required this.colorValue,
    required this.tags,
  });

  final String id;
  final String name;
  final String subtitle;
  final String priceLabel;
  final String emoji;
  final int colorValue;
  final List<String> tags;
}

class Story {
  Story({
    required this.id,
    required this.title,
    required this.body,
    required this.tags,
    required this.createdAt,
    this.imagePath,
    this.liked = false,
  });

  final String id;
  final String title;
  final String body;
  final List<String> tags;
  final DateTime createdAt;
  final String? imagePath;
  final bool liked;

  factory Story.fromJson(Map<String, dynamic> json) => Story(
    id: json['id'] as String,
    title: json['title'] as String,
    body: json['body'] as String,
    tags: List<String>.from(json['tags'] as List<dynamic>),
    createdAt: DateTime.parse(json['createdAt'] as String),
    imagePath: json['imagePath'] as String?,
    liked: json['liked'] as bool? ?? false,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'body': body,
    'tags': tags,
    'createdAt': createdAt.toIso8601String(),
    'imagePath': imagePath,
    'liked': liked,
  };
}

class Reminder {
  Reminder({
    required this.id,
    required this.name,
    required this.date,
    this.note = '',
    this.notificationEnabled = true,
  });

  final String id;
  final String name;
  final DateTime date;
  final String note;
  final bool notificationEnabled;

  factory Reminder.fromJson(Map<String, dynamic> json) => Reminder(
    id: json['id'] as String,
    name: json['name'] as String,
    date: DateTime.parse(json['date'] as String),
    note: json['note'] as String? ?? '',
    notificationEnabled: json['notificationEnabled'] as bool? ?? true,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'date': date.toIso8601String(),
    'note': note,
    'notificationEnabled': notificationEnabled,
  };
}

class LocalSnapshot {
  const LocalSnapshot({
    this.favoriteGiftIds = const {},
    this.stories = const [],
    this.reminders = const [],
    this.history = const [],
  });

  final Set<String> favoriteGiftIds;
  final List<Story> stories;
  final List<Reminder> reminders;
  final List<GiftRecommendation> history;
}
