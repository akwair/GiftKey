import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:giftkey/application/app_controller.dart';
import 'package:giftkey/core/giftkey_theme.dart';
import 'package:giftkey/data/gift_catalog.dart';
import 'package:giftkey/domain/models.dart';
import 'package:giftkey/presentation/widgets/common.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _descriptionController = TextEditingController();
  RangeValues _budget = const RangeValues(500, 2000);

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }

  void _update(RecipientProfile profile) {
    ref.read(appControllerProvider.notifier).updateProfile(profile);
  }

  Future<void> _importText() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['txt', 'md'],
      withData: true,
    );
    final bytes = result?.files.single.bytes;
    if (bytes == null || !mounted) return;
    final text = utf8.decode(bytes, allowMalformed: true);
    final profile = ref
        .read(appControllerProvider)
        .profile
        .copyWith(importedText: text);
    _update(profile);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已导入 ${profile.importedText.length} 个字符，仅用于生成本次推荐'),
        ),
      );
    }
  }

  Future<void> _generate() async {
    final controller = ref.read(appControllerProvider.notifier);
    try {
      await controller.generateRecommendations();
      if (mounted) context.push('/results');
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final profile = state.profile;
    return ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        const PageHeader(
          title: 'GiftKey',
          trailing: Icon(LucideIcons.search, size: 20),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '为重要的人，找到\n恰到好处的礼物',
                style: Theme.of(context).textTheme.headlineLarge,
              ),
              const SizedBox(height: 9),
              Text(
                '不是更多商品，而是更懂你们关系的三份答案。',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: Colors.black54),
              ),
              const SizedBox(height: 20),
              _ClueProgress(profile: profile),
              const SizedBox(height: 18),
              TextField(
                controller: _descriptionController,
                minLines: 3,
                maxLines: 5,
                maxLength: 2000,
                onChanged: (value) =>
                    _update(profile.copyWith(freeText: value)),
                decoration: InputDecoration(
                  hintText: '描述 TA 的喜好、最近提到的心愿，或你想传达的心意…',
                  counterText: '',
                  suffixIcon: IconButton(
                    onPressed: _importText,
                    tooltip: '导入聊天文本',
                    icon: const Icon(LucideIcons.fileText, size: 20),
                  ),
                ),
              ),
              if (profile.importedText.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(
                      LucideIcons.upload,
                      size: 15,
                      color: GiftKeyColors.sage,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '已导入 ${profile.importedText.length} 字聊天线索',
                      style: const TextStyle(
                        fontSize: 12,
                        color: GiftKeyColors.sage,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              _SingleChoiceSection(
                title: '你们的关系',
                options: const ['伴侣', '父母', '朋友', '同事'],
                value: profile.relationship,
                onChanged: (value) =>
                    _update(profile.copyWith(relationship: value)),
              ),
              const SizedBox(height: 18),
              _SingleChoiceSection(
                title: '年龄阶段',
                options: const ['18-25', '25-35', '35-50', '50+'],
                value: profile.ageRange,
                onChanged: (value) =>
                    _update(profile.copyWith(ageRange: value)),
              ),
              const SizedBox(height: 18),
              _MultiChoiceSection(
                title: '送礼场景',
                options: const ['生日', '纪念日', '感谢', '探望', '道歉'],
                values: profile.occasions,
                onChanged: (values) =>
                    _update(profile.copyWith(occasions: values)),
              ),
              const SizedBox(height: 18),
              _MultiChoiceSection(
                title: 'TA 喜欢什么',
                options: const ['阅读', '摄影', '音乐', '旅行', '居家', '咖啡'],
                values: profile.interests,
                onChanged: (values) =>
                    _update(profile.copyWith(interests: values)),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  const Expanded(child: SectionHeader(title: '预算范围')),
                  Text(
                    '¥${_budget.start.round()} - ¥${_budget.end.round()}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              RangeSlider(
                values: _budget,
                min: 100,
                max: 3000,
                divisions: 29,
                labels: RangeLabels(
                  '¥${_budget.start.round()}',
                  '¥${_budget.end.round()}',
                ),
                onChanged: (values) {
                  setState(() => _budget = values);
                  _update(
                    profile.copyWith(
                      budgetMin: values.start.round(),
                      budgetMax: values.end.round(),
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),
              const SectionHeader(title: '今日灵感'),
              const SizedBox(height: 10),
              SizedBox(
                height: 190,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: 3,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final gift = giftCatalog[index];
                    return SizedBox(
                      width: 178,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              GiftVisual(gift: gift, height: 98),
                              const SizedBox(height: 9),
                              Text(
                                gift.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                gift.priceLabel,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: GiftKeyColors.coralDark,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 18),
              if (state.loading) ...[
                _RecommendationRunProgress(
                  label:
                      state.runStageLabel ??
                      '\u6b63\u5728\u6574\u7406\u63a8\u8350',
                  progress: state.runProgress,
                ),
                const SizedBox(height: 12),
              ],
              PrimaryButton(
                label: profile.canRecommend ? '生成 3 份专属推荐' : '补充线索后生成推荐',
                icon: LucideIcons.sparkles,
                loading: state.loading,
                onPressed: _generate,
              ),
              const SizedBox(height: 8),
              Center(
                child: Text(
                  '聊天文本不会写入故事或公开展示',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: Colors.black45),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RecommendationRunProgress extends StatelessWidget {
  const _RecommendationRunProgress({
    required this.label,
    required this.progress,
  });

  final String label;
  final double progress;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: GiftKeyColors.ink,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: GiftKeyColors.coral,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              '${(progress * 100).round()}%',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            minHeight: 7,
            value: progress.clamp(0, 1),
            color: GiftKeyColors.coral,
            backgroundColor: Colors.white12,
          ),
        ),
      ],
    ),
  );
}

class _ClueProgress extends StatelessWidget {
  const _ClueProgress({required this.profile});
  final RecipientProfile profile;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: GiftKeyColors.ink,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(LucideIcons.gift, color: Colors.white, size: 18),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                '礼物线索',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              '${profile.completedClues}/5',
              style: const TextStyle(color: Colors.white70),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            minHeight: 7,
            value: profile.progress,
            color: GiftKeyColors.coral,
            backgroundColor: Colors.white12,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          profile.validationMessage ?? '线索已完整，可以开始匹配',
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ],
    ),
  );
}

class _SingleChoiceSection extends StatelessWidget {
  const _SingleChoiceSection({
    required this.title,
    required this.options,
    required this.value,
    required this.onChanged,
  });
  final String title;
  final List<String> options;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SectionHeader(title: title),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: options
            .map(
              (option) => ChoicePill(
                label: option,
                selected: value == option,
                onSelected: (_) => onChanged(option),
              ),
            )
            .toList(),
      ),
    ],
  );
}

class _MultiChoiceSection extends StatelessWidget {
  const _MultiChoiceSection({
    required this.title,
    required this.options,
    required this.values,
    required this.onChanged,
  });
  final String title;
  final List<String> options;
  final List<String> values;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SectionHeader(title: title),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: options
            .map(
              (option) => ChoicePill(
                label: option,
                selected: values.contains(option),
                onSelected: (selected) {
                  final next = [...values];
                  selected ? next.add(option) : next.remove(option);
                  onChanged(next);
                },
              ),
            )
            .toList(),
      ),
    ],
  );
}
