import 'package:flutter_test/flutter_test.dart';
import 'package:giftkey/domain/models.dart';

void main() {
  test(
    'clue progress counts the five decisions needed for recommendations',
    () {
      const empty = RecipientProfile();
      expect(empty.completedClues, 0);
      expect(empty.progress, 0);

      const complete = RecipientProfile(
        relationship: '伴侣',
        ageRange: '25-35',
        occasions: ['生日'],
        interests: ['阅读'],
        budgetMin: 300,
        budgetMax: 1000,
      );
      expect(complete.completedClues, 5);
      expect(complete.progress, 1);
      expect(complete.canRecommend, isTrue);
    },
  );

  test('profile refuses an inverted budget range', () {
    const profile = RecipientProfile(
      relationship: '朋友',
      ageRange: '18-25',
      occasions: ['生日'],
      interests: ['摄影'],
      budgetMin: 1000,
      budgetMax: 100,
    );

    expect(profile.canRecommend, isFalse);
    expect(profile.validationMessage, '预算上限不能低于下限');
  });

  test('imported chat is capped at 20000 characters', () {
    final profile = const RecipientProfile().copyWith(
      importedText: List.filled(21000, '礼').join(),
    );
    expect(profile.importedText.length, 20000);
  });
}
