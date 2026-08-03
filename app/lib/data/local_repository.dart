import 'dart:convert';

import 'package:giftkey/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

abstract class KeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class MemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }
}

class SharedPreferencesKeyValueStore implements KeyValueStore {
  @override
  Future<String?> read(String key) async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getString(key);
  }

  @override
  Future<void> write(String key, String value) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(key, value);
  }
}

class DeviceIdentityStore {
  DeviceIdentityStore(this._store, {String Function()? generateUuid})
    : _generateUuid = generateUuid ?? const Uuid().v4;

  static const _storageKey = 'giftkey.device.id.v1';
  final KeyValueStore _store;
  final String Function() _generateUuid;

  Future<String> getOrCreate() async {
    final existing = await _store.read(_storageKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final created = _generateUuid();
    await _store.write(_storageKey, created);
    return created;
  }
}

class JsonLocalRepository {
  JsonLocalRepository(this._store);

  static const _storageKey = 'giftkey.local.v1';
  final KeyValueStore _store;

  Future<LocalSnapshot> load() async {
    final encoded = await _store.read(_storageKey);
    if (encoded == null || encoded.isEmpty) {
      return const LocalSnapshot();
    }
    final json = jsonDecode(encoded) as Map<String, dynamic>;
    return LocalSnapshot(
      favoriteGiftIds: Set<String>.from(
        json['favoriteGiftIds'] as List<dynamic>? ?? const [],
      ),
      stories: (json['stories'] as List<dynamic>? ?? const [])
          .map((item) => Story.fromJson(item as Map<String, dynamic>))
          .toList(),
      reminders: (json['reminders'] as List<dynamic>? ?? const [])
          .map((item) => Reminder.fromJson(item as Map<String, dynamic>))
          .toList(),
      history: (json['history'] as List<dynamic>? ?? const [])
          .map(
            (item) => GiftRecommendation.fromJson(item as Map<String, dynamic>),
          )
          .toList(),
    );
  }

  Future<void> toggleFavorite(String giftId) async {
    final snapshot = await load();
    final favorites = {...snapshot.favoriteGiftIds};
    favorites.contains(giftId)
        ? favorites.remove(giftId)
        : favorites.add(giftId);
    await _save(
      LocalSnapshot(
        favoriteGiftIds: favorites,
        stories: snapshot.stories,
        reminders: snapshot.reminders,
        history: snapshot.history,
      ),
    );
  }

  Future<void> saveStory(Story story) async {
    final snapshot = await load();
    await _save(
      LocalSnapshot(
        favoriteGiftIds: snapshot.favoriteGiftIds,
        stories: [
          story,
          ...snapshot.stories.where((item) => item.id != story.id),
        ],
        reminders: snapshot.reminders,
        history: snapshot.history,
      ),
    );
  }

  Future<void> saveReminder(Reminder reminder) async {
    final snapshot = await load();
    await _save(
      LocalSnapshot(
        favoriteGiftIds: snapshot.favoriteGiftIds,
        stories: snapshot.stories,
        reminders: [
          reminder,
          ...snapshot.reminders.where((item) => item.id != reminder.id),
        ],
        history: snapshot.history,
      ),
    );
  }

  Future<void> saveHistory(List<GiftRecommendation> recommendations) async {
    final snapshot = await load();
    await _save(
      LocalSnapshot(
        favoriteGiftIds: snapshot.favoriteGiftIds,
        stories: snapshot.stories,
        reminders: snapshot.reminders,
        history: [...recommendations, ...snapshot.history].take(30).toList(),
      ),
    );
  }

  Future<void> _save(LocalSnapshot snapshot) => _store.write(
    _storageKey,
    jsonEncode({
      'favoriteGiftIds': snapshot.favoriteGiftIds.toList(),
      'stories': snapshot.stories.map((item) => item.toJson()).toList(),
      'reminders': snapshot.reminders.map((item) => item.toJson()).toList(),
      'history': snapshot.history.map((item) => item.toJson()).toList(),
    }),
  );
}
