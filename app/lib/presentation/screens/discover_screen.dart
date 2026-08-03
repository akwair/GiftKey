import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:giftkey/application/app_controller.dart';
import 'package:giftkey/core/giftkey_theme.dart';
import 'package:giftkey/data/gift_catalog.dart';
import 'package:giftkey/domain/models.dart';
import 'package:giftkey/presentation/widgets/common.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

final _seedStories = [
  Story(
    id: 'seed-mom',
    title: '给妈妈的 50 岁生日惊喜：一份留住时光的定制影集',
    body: '我把这一年散落在手机里的照片重新整理，给每一页写了一句当时没说出口的话。',
    tags: const ['生日惊喜', '家人'],
    createdAt: DateTime(2026, 5, 12),
  ),
  Story(
    id: 'seed-work',
    title: '职场新起点：送给挚友的“底气”三件套',
    body: '礼物不需要替她解决所有问题，但可以提醒她：准备已经足够，慢慢来。',
    tags: const ['职场晋升', '朋友'],
    createdAt: DateTime(2026, 6, 8),
  ),
  Story(
    id: 'seed-anniversary',
    title: '没有昂贵礼物，我们把第一次旅行重新走了一遍',
    body: '同一条街、同一家小店，变化的是时间，不变的是仍愿意一起出发。',
    tags: const ['周年纪念', '伴侣'],
    createdAt: DateTime(2026, 7, 1),
  ),
];

class DiscoverScreen extends ConsumerStatefulWidget {
  const DiscoverScreen({super.key});

  @override
  ConsumerState<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends ConsumerState<DiscoverScreen> {
  String _topic = '全部';

  @override
  Widget build(BuildContext context) {
    final localStories = ref.watch(
      appControllerProvider.select((state) => state.local.stories),
    );
    final stories = [...localStories, ..._seedStories];
    final visible = _topic == '全部'
        ? stories
        : stories.where((story) => story.tags.contains(_topic)).toList();
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton(
        onPressed: () => context.push('/compose'),
        tooltip: '发布礼物故事',
        child: const Icon(LucideIcons.plus),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 90),
        children: [
          const PageHeader(
            title: '发现灵感',
            trailing: Icon(LucideIcons.search, size: 20),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '把心意说成故事',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 6),
                const Text(
                  '真实送礼经历，比一份商品清单更能带来灵感。',
                  style: TextStyle(color: Colors.black54),
                ),
                const SizedBox(height: 17),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: ['全部', '生日惊喜', '职场晋升', '周年纪念']
                        .map(
                          (topic) => Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoicePill(
                              label: topic,
                              selected: _topic == topic,
                              onSelected: (_) => setState(() => _topic = topic),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: GiftKeyColors.ink,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        LucideIcons.sparkles,
                        color: GiftKeyColors.coral,
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '本周灵感：把礼物变成一次共同经历',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(height: 3),
                            Text(
                              '不只送出物品，也为彼此留出一段时间。',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                SectionHeader(
                  title: '礼物故事',
                  action: Text(
                    '${visible.length} 篇',
                    style: const TextStyle(color: Colors.black45),
                  ),
                ),
                const SizedBox(height: 10),
                if (visible.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(child: Text('还没有这个话题的故事，发布第一篇吧。')),
                  )
                else
                  ...visible.asMap().entries.map(
                    (entry) => _StoryCard(
                      story: entry.value,
                      gift: giftCatalog[(entry.key + 2) % giftCatalog.length],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StoryCard extends StatelessWidget {
  const _StoryCard({required this.story, required this.gift});
  final Story story;
  final Gift gift;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GiftVisual(gift: gift, height: 176),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  children: story.tags
                      .map(
                        (tag) => Text(
                          '#$tag',
                          style: const TextStyle(
                            fontSize: 11,
                            color: GiftKeyColors.coralDark,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 8),
                Text(
                  story.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 7),
                Text(
                  story.body,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.black54),
                ),
                const SizedBox(height: 12),
                const Row(
                  children: [
                    CircleAvatar(
                      radius: 11,
                      backgroundColor: GiftKeyColors.warmPink,
                      child: Icon(
                        LucideIcons.gift,
                        size: 12,
                        color: GiftKeyColors.coralDark,
                      ),
                    ),
                    SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'GiftKey 用户',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(LucideIcons.heart, size: 17),
                    SizedBox(width: 4),
                    Text('收藏', style: TextStyle(fontSize: 12)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
