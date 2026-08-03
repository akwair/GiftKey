import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:giftkey/application/app_controller.dart';
import 'package:giftkey/core/giftkey_theme.dart';
import 'package:giftkey/data/gift_catalog.dart';
import 'package:giftkey/presentation/widgets/common.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';

class RecommendationResultsScreen extends ConsumerWidget {
  const RecommendationResultsScreen({super.key});

  Future<void> _share(BuildContext context, WidgetRef ref) async {
    final result = ref.read(appControllerProvider).result;
    if (result == null) return;
    final text = StringBuffer('GiftKey 为我找到的礼物灵感：\n');
    for (final recommendation in result.recommendations) {
      final gift = giftById(recommendation.giftId);
      text.writeln('• ${gift.name}：${recommendation.reason}');
    }
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        text: text.toString(),
        subject: '我的 GiftKey 礼物清单',
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final result = state.result;
    if (result == null) {
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: context.pop,
            icon: const Icon(LucideIcons.arrowLeft),
          ),
        ),
        body: Center(
          child: FilledButton(
            onPressed: context.pop,
            child: const Text('返回填写礼物线索'),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        backgroundColor: GiftKeyColors.porcelain,
        leading: IconButton(
          onPressed: context.pop,
          tooltip: '返回',
          icon: const Icon(LucideIcons.arrowLeft),
        ),
        title: const Text('AI 推荐结果'),
        actions: [
          IconButton(
            onPressed: () => _share(context, ref),
            tooltip: '分享推荐清单',
            icon: const Icon(LucideIcons.share2),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: GiftKeyColors.warmPink,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  LucideIcons.sparkles,
                  color: GiftKeyColors.coralDark,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        result.offline ? '离线演示推荐' : '专属推荐已生成',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 3),
                      Text(result.summary),
                      if (result.usesDemoData) ...[
                        const SizedBox(height: 8),
                        const Row(
                          children: [
                            Icon(
                              LucideIcons.info,
                              size: 14,
                              color: GiftKeyColors.coralDark,
                            ),
                            SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '演示商品数据，不代表实时成交价',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: GiftKeyColors.coralDark,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => context.push('/advisor'),
            icon: const Icon(LucideIcons.messageCircle, size: 18),
            label: const Text('\u7ee7\u7eed\u95ee\u987e\u95ee'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          const SizedBox(height: 22),
          Text('三种表达心意的方向', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 5),
          const Text(
            '每一份都来自同一组线索，但表达方式不同。',
            style: TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 14),
          ...result.recommendations.map((recommendation) {
            final gift = giftById(recommendation.giftId);
            final favorite = state.local.favoriteGiftIds.contains(gift.id);
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      GiftVisual(gift: gift, height: 132),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              gift.name,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: GiftKeyColors.warmPink,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${recommendation.matchScore}% 匹配',
                              style: const TextStyle(
                                fontSize: 11,
                                color: GiftKeyColors.coralDark,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        recommendation.bestOffer?.payableLabel ??
                            gift.priceLabel,
                        style: const TextStyle(
                          color: GiftKeyColors.coralDark,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (recommendation.bestOffer != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          '最低实付 · ${recommendation.bestOffer!.source} · 比较 ${recommendation.offers.length} 个来源',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black54,
                          ),
                        ),
                        const SizedBox(height: 10),
                        ...recommendation.offers
                            .take(3)
                            .map(
                              (offer) => Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 5,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      offer == recommendation.bestOffer
                                          ? LucideIcons.badgeCheck
                                          : LucideIcons.store,
                                      size: 16,
                                      color: offer == recommendation.bestOffer
                                          ? GiftKeyColors.sage
                                          : Colors.black45,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        offer.source,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                    ),
                                    Text(
                                      offer.payableLabel,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        if (recommendation.riskNotes.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(
                            recommendation.riskNotes.first,
                            style: TextStyle(
                              fontSize: 12,
                              color: recommendation.riskLevel == 'high'
                                  ? GiftKeyColors.coralDark
                                  : Colors.black54,
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: 10),
                      Text(recommendation.reason),
                      const SizedBox(height: 9),
                      Text(
                        '“${recommendation.emotionalAngle}”',
                        style: const TextStyle(
                          color: GiftKeyColors.sage,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => ref
                              .read(appControllerProvider.notifier)
                              .toggleFavorite(gift.id),
                          icon: Icon(
                            favorite ? Icons.favorite : LucideIcons.heart,
                            size: 18,
                          ),
                          label: Text(favorite ? '已收藏' : '收藏礼物'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 6),
          PrimaryButton(
            label: '分享推荐清单',
            icon: LucideIcons.share2,
            onPressed: () => _share(context, ref),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: context.pop,
            icon: const Icon(LucideIcons.wandSparkles, size: 18),
            label: const Text('调整线索并重新推荐'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
