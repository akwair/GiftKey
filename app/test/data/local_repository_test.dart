import 'package:flutter_test/flutter_test.dart';
import 'package:giftkey/data/local_repository.dart';
import 'package:giftkey/domain/models.dart';

void main() {
  test(
    'favorites, stories and reminders survive repository recreation',
    () async {
      final store = MemoryKeyValueStore();
      final first = JsonLocalRepository(store);
      await first.toggleFavorite('memory-lamp');
      await first.saveStory(
        Story(
          id: 'story-1',
          title: '花开时，她笑了',
          body: '一次安静的生日惊喜。',
          tags: const ['生日惊喜'],
          createdAt: DateTime(2026, 7, 24),
        ),
      );
      await first.saveReminder(
        Reminder(id: 'reminder-1', name: '妈妈生日', date: DateTime(2026, 9, 2)),
      );

      final restored = JsonLocalRepository(store);
      final snapshot = await restored.load();

      expect(snapshot.favoriteGiftIds, contains('memory-lamp'));
      expect(snapshot.stories.single.title, '花开时，她笑了');
      expect(snapshot.reminders.single.name, '妈妈生日');
    },
  );

  test('toggling a favorite twice removes it', () async {
    final repository = JsonLocalRepository(MemoryKeyValueStore());
    await repository.toggleFavorite('film-camera');
    await repository.toggleFavorite('film-camera');

    expect((await repository.load()).favoriteGiftIds, isEmpty);
  });
  test('anonymous device id survives identity store recreation', () async {
    final store = MemoryKeyValueStore();
    final first = DeviceIdentityStore(
      store,
      generateUuid: () => '11111111-1111-4111-8111-111111111111',
    );
    final firstId = await first.getOrCreate();
    final restored = DeviceIdentityStore(
      store,
      generateUuid: () => 'should-not-be-used',
    );

    expect(firstId, '11111111-1111-4111-8111-111111111111');
    expect(await restored.getOrCreate(), firstId);
  });
}
