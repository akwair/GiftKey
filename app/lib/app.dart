import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:giftkey/core/giftkey_theme.dart';
import 'package:giftkey/data/giftkey_api.dart';
import 'package:giftkey/data/local_repository.dart';
import 'package:giftkey/application/app_controller.dart';
import 'package:giftkey/presentation/root_shell.dart';
import 'package:giftkey/presentation/screens/advisor_screen.dart';
import 'package:giftkey/presentation/screens/recommendation_results_screen.dart';
import 'package:giftkey/presentation/screens/story_editor_screen.dart';
import 'package:go_router/go_router.dart';

final _router = GoRouter(
  routes: [
    GoRoute(path: '/', builder: (_, _) => const RootShell()),
    GoRoute(
      path: '/results',
      builder: (_, _) => const RecommendationResultsScreen(),
    ),
    GoRoute(path: '/compose', builder: (_, _) => const StoryEditorScreen()),
    GoRoute(
      path: '/advisor',
      builder: (_, _) =>
          const Scaffold(body: SafeArea(bottom: false, child: AdvisorScreen())),
    ),
  ],
);

class GiftKeyApp extends StatelessWidget {
  const GiftKeyApp({super.key, this.api, this.repository});

  final GiftKeyApi? api;
  final JsonLocalRepository? repository;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        if (api != null) giftKeyApiProvider.overrideWithValue(api!),
        if (repository != null)
          localRepositoryProvider.overrideWithValue(repository!),
      ],
      child: MaterialApp.router(
        title: 'GiftKey',
        debugShowCheckedModeBanner: false,
        theme: buildGiftKeyTheme(),
        routerConfig: _router,
        builder: (context, child) => ColoredBox(
          color: GiftKeyColors.mist,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: SizedBox.expand(child: child),
            ),
          ),
        ),
      ),
    );
  }
}
