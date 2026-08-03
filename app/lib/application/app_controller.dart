import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:giftkey/data/giftkey_api.dart';
import 'package:giftkey/data/local_repository.dart';
import 'package:giftkey/domain/models.dart';

const _apiBaseUrl = String.fromEnvironment(
  'GIFTKEY_API_BASE_URL',
  defaultValue: 'http://127.0.0.1:8787',
);

final localRepositoryProvider = Provider<JsonLocalRepository>(
  (_) => JsonLocalRepository(SharedPreferencesKeyValueStore()),
);
final deviceIdentityProvider = Provider<DeviceIdentityStore>(
  (_) => DeviceIdentityStore(SharedPreferencesKeyValueStore()),
);
final giftKeyApiProvider = Provider<GiftKeyApi>(
  (ref) => GiftKeyApi(
    baseUrl: _apiBaseUrl,
    deviceIdProvider: ref.read(deviceIdentityProvider).getOrCreate,
  ),
);
final appControllerProvider = NotifierProvider<AppController, AppState>(
  AppController.new,
);

class AppState {
  const AppState({
    this.profile = const RecipientProfile(budgetMin: 500, budgetMax: 2000),
    this.local = const LocalSnapshot(),
    this.result,
    this.loading = false,
    this.runProgress = 0,
    this.runStageLabel,
    this.errorMessage,
  });

  final RecipientProfile profile;
  final LocalSnapshot local;
  final RecommendationResult? result;
  final bool loading;
  final double runProgress;
  final String? runStageLabel;
  final String? errorMessage;

  AppState copyWith({
    RecipientProfile? profile,
    LocalSnapshot? local,
    RecommendationResult? result,
    bool clearResult = false,
    bool? loading,
    double? runProgress,
    String? runStageLabel,
    bool clearRunStage = false,
    String? errorMessage,
    bool clearError = false,
  }) => AppState(
    profile: profile ?? this.profile,
    local: local ?? this.local,
    result: clearResult ? null : result ?? this.result,
    loading: loading ?? this.loading,
    runProgress: runProgress ?? this.runProgress,
    runStageLabel: clearRunStage ? null : runStageLabel ?? this.runStageLabel,
    errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
  );
}

class AppController extends Notifier<AppState> {
  JsonLocalRepository get _repository => ref.read(localRepositoryProvider);
  GiftKeyApi get _api => ref.read(giftKeyApiProvider);

  @override
  AppState build() {
    Future<void>.microtask(refreshLocal);
    return const AppState();
  }

  void updateProfile(RecipientProfile profile) {
    state = state.copyWith(
      profile: profile,
      clearError: true,
      clearResult: true,
    );
  }

  Future<RecommendationResult> generateRecommendations() async {
    if (!state.profile.canRecommend) {
      throw GiftKeyApiException(state.profile.validationMessage ?? '请先完善礼物线索');
    }
    state = state.copyWith(
      loading: true,
      runProgress: 0.02,
      runStageLabel: '准备礼物线索',
      clearError: true,
    );
    try {
      final result = await _api.recommendWithProgress(
        state.profile,
        onProgress: (progress) {
          state = state.copyWith(
            runProgress: progress.progress,
            runStageLabel: progress.label,
          );
        },
      );
      await _repository.saveHistory(result.recommendations);
      state = state.copyWith(
        result: result,
        loading: false,
        runProgress: 1,
        clearRunStage: true,
      );
      await refreshLocal();
      return result;
    } catch (_) {
      const result = RecommendationResult(
        summary: '当前使用离线示例，连接服务后可重新生成专属方案',
        offline: true,
        recommendations: [
          GiftRecommendation(
            giftId: 'memory-lamp',
            reason: '柔和灯光与专属寄语适合表达稳定陪伴。',
            emotionalAngle: '把重要时刻留在每天亮起的光里',
            matchScore: 92,
          ),
          GiftRecommendation(
            giftId: 'custom-notebook',
            reason: '实用又能加入姓名、日期等独有细节。',
            emotionalAngle: '把未来值得期待的小事一页页写下',
            matchScore: 88,
          ),
          GiftRecommendation(
            giftId: 'film-camera',
            reason: '让收礼和共同体验发生在同一份礼物里。',
            emotionalAngle: '下一段回忆，从按下快门开始',
            matchScore: 84,
          ),
        ],
      );
      await _repository.saveHistory(result.recommendations);
      state = state.copyWith(
        result: result,
        loading: false,
        runProgress: 1,
        clearRunStage: true,
      );
      await refreshLocal();
      return result;
    }
  }

  Future<void> toggleFavorite(String giftId) async {
    await _repository.toggleFavorite(giftId);
    await refreshLocal();
  }

  Future<void> publishStory(Story story) async {
    await _repository.saveStory(story);
    await refreshLocal();
  }

  Future<void> saveReminder(Reminder reminder) async {
    await _repository.saveReminder(reminder);
    await refreshLocal();
  }

  Future<({String title, String body})> polishStory({
    required String title,
    required String body,
  }) => _api.polishStory(title: title, body: body);

  Future<void> refreshLocal() async {
    try {
      state = state.copyWith(local: await _repository.load());
    } catch (_) {
      state = state.copyWith(local: const LocalSnapshot());
    }
  }
}
