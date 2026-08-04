import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:giftkey/application/app_controller.dart';
import 'package:giftkey/data/zhipu_ai_service.dart';
import 'package:giftkey/domain/models.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

const _zhipuApiKey = String.fromEnvironment('ZHIPU_API_KEY');

final zhipuAiServiceProvider = Provider<ZhipuAiService?>((_) {
  if (_zhipuApiKey.isEmpty) return null;
  return ZhipuAiService(apiKey: _zhipuApiKey);
});

// SwiftUI GiftTheme equivalents scoped to the home screen.
abstract final class _HomeColors {
  static const background = Color(0xFFF8F9FB);
  static const brandRed = Color(0xFFA62B2B);
  static const brandRedLight = Color(0x1FA62B2B);
  static const titleDark = Color(0xFF261F1F);
  static const secondaryText = Color(0xFF8C8C94);
  static const chipBackground = Color(0xFFF0F0F5);
  static const inputBackground = Color(0xFFF5F5F7);
}

enum _DimensionPicker { relationship, age, budget }

abstract final class _GiftSelectionData {
  static const relationQuickTags = ['伴侣', '父母', '朋友', '同事'];
  static const relationshipOptions = [
    '伴侣',
    '父母',
    '朋友',
    '同事',
    '师长',
    '客户',
    '其他',
  ];
  static const ageRangeOptions = [
    '18 岁以下',
    '18 - 24 岁',
    '25 - 35 岁',
    '36 - 45 岁',
    '46 - 60 岁',
    '60 岁以上',
  ];
  static const budgetOptions = [
    '¥100 以下',
    '¥100 - ¥500',
    '¥500 - ¥2000',
    '¥2000 - ¥5000',
    '¥5000 以上',
  ];
  static const defaultOccasions = ['生日', '纪念日', '乔迁', '晋升', '探望', '谢礼'];
  static const occasionOtherLabel = '其他...';
  static const interestOptions = ['阅读', '摄影', '音乐', '旅行', '居家', '咖啡'];
}

(int min, int max) _budgetRangeForLabel(String label) => switch (label) {
  '¥100 以下' => (0, 100),
  '¥100 - ¥500' => (100, 500),
  '¥500 - ¥2000' => (500, 2000),
  '¥2000 - ¥5000' => (2000, 5000),
  '¥5000 以上' => (5000, 10000),
  _ => (500, 2000),
};

String _budgetLabelForRange(int min, int max) {
  for (final option in _GiftSelectionData.budgetOptions) {
    final range = _budgetRangeForLabel(option);
    if (range.$1 == min && range.$2 == max) return option;
  }
  if (max <= 100) return '¥100 以下';
  if (min >= 5000) return '¥5000 以上';
  return '¥$min - ¥$max';
}

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _descriptionController = TextEditingController();
  final _customOccasionController = TextEditingController();
  final _customOccasionFocus = FocusNode();

  _DimensionPicker? _activePicker;
  late List<String> _occasionOptions;
  String _selectedOccasion = '生日';
  String _budgetLabel = '¥500 - ¥2000';

  bool _zhipuLoading = false;

  @override
  void initState() {
    super.initState();
    _occasionOptions = [..._GiftSelectionData.defaultOccasions];
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncFromProfile());
  }

  void _syncFromProfile() {
    final profile = ref.read(appControllerProvider).profile;
    _descriptionController.text = profile.freeText;

    if (profile.ageRange.isEmpty ||
        profile.occasions.isEmpty ||
        profile.relationship.isEmpty) {
      var next = profile;
      if (profile.ageRange.isEmpty) {
        next = next.copyWith(ageRange: '25 - 35 岁');
      }
      if (profile.occasions.isEmpty) {
        next = next.copyWith(occasions: const ['生日']);
        _selectedOccasion = '生日';
      } else {
        _selectedOccasion = profile.occasions.first;
      }
      if (next != profile) {
        _update(next);
      }
    } else {
      _selectedOccasion = profile.occasions.first;
    }

    _budgetLabel = _budgetLabelForRange(profile.budgetMin, profile.budgetMax);
    setState(() {});
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _customOccasionController.dispose();
    _customOccasionFocus.dispose();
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
    final zhipuService = ref.read(zhipuAiServiceProvider);
    final profile = ref.read(appControllerProvider).profile;

    if (zhipuService != null) {
      setState(() => _zhipuLoading = true);
      try {
        final results = await zhipuService.recommendGifts(
          relationship: profile.relationship,
          age: profile.ageRange,
          occasion: profile.occasions.isNotEmpty ? profile.occasions.first : '生日',
          budget: _budgetLabel,
          userDescription: profile.freeText,
        );
        if (!mounted) return;
        setState(() => _zhipuLoading = false);
        _showZhipuResults(results);
        return;
      } on NeedsMoreInfoException catch (e) {
        if (!mounted) return;
        setState(() => _zhipuLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.question)),
        );
        return;
      } catch (e) {
        if (!mounted) return;
        setState(() => _zhipuLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('智谱 AI：$e，正在使用备选方案...')),
        );
      }
    }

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

  void _showZhipuResults(List<ZhipuGiftRecommendation> results) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        minChildSize: 0.5,
        maxChildSize: 0.92,
        builder: (_, scrollController) => _ZhipuResultsSheet(
          results: results,
          scrollController: scrollController,
        ),
      ),
    );
  }

  void _showSearchHint() {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('搜索'),
        content: const Text('礼物与灵感搜索功能即将上线。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('好的'),
          ),
        ],
      ),
    );
  }

  void _openPicker(_DimensionPicker picker) {
    setState(() => _activePicker = picker);
    _showPickerSheet(picker);
  }

  Future<void> _showPickerSheet(_DimensionPicker picker) async {
    final profile = ref.read(appControllerProvider).profile;
    late final String title;
    late final List<String> options;
    late final String? selected;

    switch (picker) {
      case _DimensionPicker.relationship:
        title = '选择关系';
        options = _GiftSelectionData.relationshipOptions;
        selected = profile.relationship.isEmpty ? null : profile.relationship;
      case _DimensionPicker.age:
        title = '选择年龄阶段';
        options = _GiftSelectionData.ageRangeOptions;
        selected = profile.ageRange.isEmpty ? '25 - 35 岁' : profile.ageRange;
      case _DimensionPicker.budget:
        title = '选择预算范围';
        options = _GiftSelectionData.budgetOptions;
        selected = _budgetLabel;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.55,
          minChildSize: 0.4,
          maxChildSize: 0.92,
          builder: (_, scrollController) {
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                  child: Row(
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(sheetContext),
                        child: const Text('取消'),
                      ),
                      Expanded(
                        child: Text(
                          title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: _HomeColors.titleDark,
                          ),
                        ),
                      ),
                      const SizedBox(width: 64),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.builder(
                    controller: scrollController,
                    itemCount: options.length,
                    itemBuilder: (_, index) {
                      final option = options[index];
                      final isSelected = selected == option;
                      return ListTile(
                        title: Text(
                          option,
                          style: const TextStyle(color: _HomeColors.titleDark),
                        ),
                        trailing: isSelected
                            ? const Icon(
                                LucideIcons.check,
                                color: _HomeColors.brandRed,
                                size: 20,
                              )
                            : null,
                        onTap: () {
                          final current = ref
                              .read(appControllerProvider)
                              .profile;
                          switch (picker) {
                            case _DimensionPicker.relationship:
                              _update(
                                current.copyWith(relationship: option),
                              );
                            case _DimensionPicker.age:
                              _update(current.copyWith(ageRange: option));
                            case _DimensionPicker.budget:
                              final range = _budgetRangeForLabel(option);
                              setState(() => _budgetLabel = option);
                              _update(
                                current.copyWith(
                                  budgetMin: range.$1,
                                  budgetMax: range.$2,
                                ),
                              );
                          }
                          Navigator.pop(sheetContext);
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    if (mounted) setState(() => _activePicker = null);
  }

  void _commitCustomOccasion() {
    final trimmed = _customOccasionController.text.trim();
    if (trimmed.isEmpty ||
        trimmed == _GiftSelectionData.occasionOtherLabel) {
      return;
    }
    if (!_occasionOptions.contains(trimmed)) {
      setState(() => _occasionOptions = [..._occasionOptions, trimmed]);
    }
    setState(() => _selectedOccasion = trimmed);
    _customOccasionController.clear();
    _customOccasionFocus.unfocus();
    final profile = ref.read(appControllerProvider).profile;
    _update(profile.copyWith(occasions: [trimmed]));
  }

  void _selectOccasion(String occasion) {
    setState(() => _selectedOccasion = occasion);
    final profile = ref.read(appControllerProvider).profile;
    _update(profile.copyWith(occasions: [occasion]));
  }

  void _toggleInterest(String interest, RecipientProfile profile) {
    final next = [...profile.interests];
    if (next.contains(interest)) {
      next.remove(interest);
    } else {
      next.add(interest);
    }
    _update(profile.copyWith(interests: next));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final profile = state.profile;
    final relationshipDisplay = profile.relationship.isEmpty
        ? '未设置'
        : profile.relationship;
    final ageDisplay = profile.ageRange.isEmpty
        ? '25 - 35 岁'
        : profile.ageRange;

    return ColoredBox(
      color: _HomeColors.background,
      child: Column(
        children: [
          _StickyHeader(onSearch: _showSearchHint),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                _RecipientCard(
                  descriptionController: _descriptionController,
                  relationship: profile.relationship,
                  importedTextLength: profile.importedText.length,
                  onDescriptionChanged: (value) =>
                      _update(profile.copyWith(freeText: value)),
                  onImport: _importText,
                  onQuickTagSelected: (tag) {
                    final next = profile.relationship == tag
                        ? profile.copyWith(relationship: '')
                        : profile.copyWith(relationship: tag);
                    _update(next);
                  },
                ),
                const SizedBox(height: 20),
                _DimensionsSection(
                  relationshipDisplay: relationshipDisplay,
                  ageDisplay: ageDisplay,
                  budgetLabel: _budgetLabel,
                  relationshipUnset: profile.relationship.isEmpty,
                  occasionOptions: _occasionOptions,
                  selectedOccasion: _selectedOccasion,
                  customOccasionController: _customOccasionController,
                  customOccasionFocus: _customOccasionFocus,
                  interests: profile.interests,
                  onRelationshipTap: () =>
                      _openPicker(_DimensionPicker.relationship),
                  onAgeTap: () => _openPicker(_DimensionPicker.age),
                  onBudgetTap: () => _openPicker(_DimensionPicker.budget),
                  onOccasionSelected: _selectOccasion,
                  onOtherOccasionTap: () => _customOccasionFocus.requestFocus(),
                  onCommitCustomOccasion: _commitCustomOccasion,
                  onInterestToggle: (interest) =>
                      _toggleInterest(interest, profile),
                ),
                const SizedBox(height: 20),
                const _InspirationSection(),
                const SizedBox(height: 12),
              ],
            ),
          ),
          _FixedBottomBar(
            loading: state.loading || _zhipuLoading,
            runStageLabel: _zhipuLoading ? '智谱 AI 正在推荐' : state.runStageLabel,
            runProgress: _zhipuLoading ? 0.5 : state.runProgress,
            onGenerate: _generate,
          ),
        ],
      ),
    );
  }
}

class _StickyHeader extends StatelessWidget {
  const _StickyHeader({required this.onSearch});
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: _HomeColors.background,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: _HomeColors.brandRed,
              shape: BoxShape.circle,
            ),
            child: const Text(
              'RK',
              style: TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 12),
          const Text(
            '礼物挑选',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: _HomeColors.brandRed,
            ),
          ),
          const Spacer(),
          IconButton(
            onPressed: onSearch,
            icon: const Icon(
              LucideIcons.search,
              size: 20,
              color: _HomeColors.titleDark,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecipientCard extends StatelessWidget {
  const _RecipientCard({
    required this.descriptionController,
    required this.relationship,
    required this.importedTextLength,
    required this.onDescriptionChanged,
    required this.onImport,
    required this.onQuickTagSelected,
  });

  final TextEditingController descriptionController;
  final String relationship;
  final int importedTextLength;
  final ValueChanged<String> onDescriptionChanged;
  final VoidCallback onImport;
  final ValueChanged<String> onQuickTagSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _homeCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Text(
                'RK',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: _HomeColors.brandRed,
                ),
              ),
              SizedBox(width: 8),
              Text(
                '你想为谁挑选礼物？',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: _HomeColors.titleDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Stack(
            alignment: Alignment.bottomRight,
            children: [
              TextField(
                controller: descriptionController,
                minLines: 4,
                maxLines: 8,
                maxLength: 2000,
                onChanged: onDescriptionChanged,
                style: const TextStyle(
                  fontSize: 15,
                  color: _HomeColors.titleDark,
                ),
                decoration: InputDecoration(
                  hintText: '描述一下 TA 的喜好、性格或最近提到的心愿...',
                  counterText: '',
                  filled: true,
                  fillColor: _HomeColors.inputBackground,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.fromLTRB(14, 14, 14, 52),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(10),
                child: OutlinedButton.icon(
                  onPressed: onImport,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _HomeColors.brandRed,
                    backgroundColor: Colors.white,
                    side: BorderSide(
                      color: _HomeColors.brandRed.withValues(alpha: 0.5),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(LucideIcons.messagesSquare, size: 14),
                  label: const Text(
                    '导入聊天记录',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                  ),
                ),
              ),
            ],
          ),
          if (importedTextLength > 0) ...[
            const SizedBox(height: 8),
            Text(
              '已导入 $importedTextLength 字聊天线索',
              style: const TextStyle(
                fontSize: 12,
                color: _HomeColors.secondaryText,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: _GiftSelectionData.relationQuickTags.map((tag) {
              final selected = relationship == tag;
              return ChoiceChip(
                label: Text(tag),
                selected: selected,
                onSelected: (_) => onQuickTagSelected(tag),
                labelStyle: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: selected
                      ? _HomeColors.brandRed
                      : _HomeColors.titleDark,
                ),
                selectedColor: _HomeColors.brandRedLight,
                backgroundColor: _HomeColors.chipBackground,
                side: BorderSide.none,
                shape: const StadiumBorder(),
                showCheckmark: false,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

class _DimensionsSection extends StatelessWidget {
  const _DimensionsSection({
    required this.relationshipDisplay,
    required this.ageDisplay,
    required this.budgetLabel,
    required this.relationshipUnset,
    required this.occasionOptions,
    required this.selectedOccasion,
    required this.customOccasionController,
    required this.customOccasionFocus,
    required this.interests,
    required this.onRelationshipTap,
    required this.onAgeTap,
    required this.onBudgetTap,
    required this.onOccasionSelected,
    required this.onOtherOccasionTap,
    required this.onCommitCustomOccasion,
    required this.onInterestToggle,
  });

  final String relationshipDisplay;
  final String ageDisplay;
  final String budgetLabel;
  final bool relationshipUnset;
  final List<String> occasionOptions;
  final String selectedOccasion;
  final TextEditingController customOccasionController;
  final FocusNode customOccasionFocus;
  final List<String> interests;
  final VoidCallback onRelationshipTap;
  final VoidCallback onAgeTap;
  final VoidCallback onBudgetTap;
  final ValueChanged<String> onOccasionSelected;
  final VoidCallback onOtherOccasionTap;
  final VoidCallback onCommitCustomOccasion;
  final ValueChanged<String> onInterestToggle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Text(
              '挑选维度',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: _HomeColors.titleDark,
              ),
            ),
            Spacer(),
            Text(
              '精准匹配',
              style: TextStyle(fontSize: 13, color: _HomeColors.secondaryText),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _DimensionRow(
          icon: LucideIcons.users,
          title: '关系',
          value: relationshipDisplay,
          isUnset: relationshipUnset,
          onTap: onRelationshipTap,
        ),
        const SizedBox(height: 12),
        _DimensionRow(
          icon: LucideIcons.user,
          title: '年龄阶段',
          value: ageDisplay,
          onTap: onAgeTap,
        ),
        const SizedBox(height: 12),
        _OccasionCard(
          occasionOptions: occasionOptions,
          selectedOccasion: selectedOccasion,
          customOccasionController: customOccasionController,
          customOccasionFocus: customOccasionFocus,
          onOccasionSelected: onOccasionSelected,
          onOtherOccasionTap: onOtherOccasionTap,
          onCommitCustomOccasion: onCommitCustomOccasion,
        ),
        const SizedBox(height: 12),
        _InterestsCard(
          interests: interests,
          onInterestToggle: onInterestToggle,
        ),
        const SizedBox(height: 12),
        _DimensionRow(
          icon: LucideIcons.wallet,
          title: '预算范围',
          value: budgetLabel,
          onTap: onBudgetTap,
        ),
      ],
    );
  }
}

class _DimensionRow extends StatelessWidget {
  const _DimensionRow({
    required this.icon,
    required this.title,
    required this.value,
    required this.onTap,
    this.isUnset = false,
  });

  final IconData icon;
  final String title;
  final String value;
  final bool isUnset;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          decoration: _homeCardDecoration(),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(icon, size: 20, color: _HomeColors.brandRed),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 13,
                          color: _HomeColors.secondaryText,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        value,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: isUnset
                              ? _HomeColors.secondaryText
                              : _HomeColors.titleDark,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  LucideIcons.chevronRight,
                  size: 16,
                  color: _HomeColors.secondaryText.withValues(alpha: 0.6),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OccasionCard extends StatelessWidget {
  const _OccasionCard({
    required this.occasionOptions,
    required this.selectedOccasion,
    required this.customOccasionController,
    required this.customOccasionFocus,
    required this.onOccasionSelected,
    required this.onOtherOccasionTap,
    required this.onCommitCustomOccasion,
  });

  final List<String> occasionOptions;
  final String selectedOccasion;
  final TextEditingController customOccasionController;
  final FocusNode customOccasionFocus;
  final ValueChanged<String> onOccasionSelected;
  final VoidCallback onOtherOccasionTap;
  final VoidCallback onCommitCustomOccasion;

  @override
  Widget build(BuildContext context) {
    final allOccasions = [
      ...occasionOptions,
      _GiftSelectionData.occasionOtherLabel,
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _homeCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(LucideIcons.calendar, size: 20, color: _HomeColors.brandRed),
              SizedBox(width: 14),
              Text(
                '场合',
                style: TextStyle(
                  fontSize: 13,
                  color: _HomeColors.secondaryText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.4,
            ),
            itemCount: allOccasions.length,
            itemBuilder: (_, index) {
              final item = allOccasions[index];
              final isOther = item == _GiftSelectionData.occasionOtherLabel;
              final selected = !isOther && selectedOccasion == item;
              return Material(
                color: selected
                    ? _HomeColors.brandRed
                    : _HomeColors.chipBackground,
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  onTap: isOther ? onOtherOccasionTap : () => onOccasionSelected(item),
                  borderRadius: BorderRadius.circular(8),
                  child: Center(
                    child: Text(
                      item,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: selected ? Colors.white : _HomeColors.titleDark,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: _HomeColors.inputBackground,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: customOccasionController,
                    focusNode: customOccasionFocus,
                    decoration: const InputDecoration(
                      hintText: '输入自定义场合...',
                      border: InputBorder.none,
                    ),
                    onSubmitted: (_) => onCommitCustomOccasion(),
                  ),
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: customOccasionController,
                  builder: (_, value, _) {
                    if (value.text.trim().isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return TextButton(
                      onPressed: onCommitCustomOccasion,
                      child: const Text(
                        '添加',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: _HomeColors.brandRed,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InterestsCard extends StatelessWidget {
  const _InterestsCard({
    required this.interests,
    required this.onInterestToggle,
  });

  final List<String> interests;
  final ValueChanged<String> onInterestToggle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _homeCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(LucideIcons.heart, size: 20, color: _HomeColors.brandRed),
              SizedBox(width: 14),
              Text(
                'TA 喜欢什么',
                style: TextStyle(
                  fontSize: 13,
                  color: _HomeColors.secondaryText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.4,
            ),
            itemCount: _GiftSelectionData.interestOptions.length,
            itemBuilder: (_, index) {
              final item = _GiftSelectionData.interestOptions[index];
              final selected = interests.contains(item);
              return Material(
                color: selected
                    ? _HomeColors.brandRed
                    : _HomeColors.chipBackground,
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  onTap: () => onInterestToggle(item),
                  borderRadius: BorderRadius.circular(8),
                  child: Center(
                    child: Text(
                      item,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: selected ? Colors.white : _HomeColors.titleDark,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _InspirationSection extends StatelessWidget {
  const _InspirationSection();

  static const _cards = [
    (
      badge: '热选',
      title: '法式极简主义香氛',
      subtitle: '适合：纪念日 / 伴侣',
      colors: [Color(0xFFD9C7B8), Color(0xFFB8A694)],
      icon: LucideIcons.droplet,
    ),
    (
      badge: null,
      title: '人体工学机械键盘',
      subtitle: '适合：生日 / 同事',
      colors: [Color(0xFFBFC7D1), Color(0xFF8C949E)],
      icon: LucideIcons.keyboard,
    ),
    (
      badge: '新品',
      title: '手工陶瓷茶具套装',
      subtitle: '适合：乔迁 / 父母',
      colors: [Color(0xFFE0DBD1), Color(0xFFB3ADA3)],
      icon: LucideIcons.coffee,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '灵感推荐',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: _HomeColors.titleDark,
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 188,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _cards.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (_, index) {
              final card = _cards[index];
              return Container(
                width: 160,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 8,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Stack(
                      children: [
                        Container(
                          width: 160,
                          height: 120,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: card.colors,
                            ),
                          ),
                          child: Icon(
                            card.icon,
                            size: 40,
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                        if (card.badge != null)
                          Positioned(
                            top: 8,
                            left: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: _HomeColors.brandRed,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                card.badge!,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            card.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: _HomeColors.titleDark,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            card.subtitle,
                            style: const TextStyle(
                              fontSize: 12,
                              color: _HomeColors.secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _FixedBottomBar extends StatelessWidget {
  const _FixedBottomBar({
    required this.loading,
    required this.runStageLabel,
    required this.runProgress,
    required this.onGenerate,
  });

  final bool loading;
  final String? runStageLabel;
  final double runProgress;
  final VoidCallback onGenerate;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: _HomeColors.background,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading) ...[
            _RecommendationRunProgress(
              label: runStageLabel ?? '正在整理推荐',
              progress: runProgress,
            ),
            const SizedBox(height: 12),
          ],
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: loading ? null : onGenerate,
              style: FilledButton.styleFrom(
                backgroundColor: _HomeColors.brandRed.withValues(
                  alpha: loading ? 0.78 : 1,
                ),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (loading)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  else
                    const Icon(LucideIcons.sparkles, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    loading ? 'AI 正在生成...' : '开始 AI 推荐',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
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
      color: _HomeColors.titleDark,
      borderRadius: BorderRadius.circular(10),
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
                color: _HomeColors.brandRed,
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
            color: _HomeColors.brandRed,
            backgroundColor: Colors.white12,
          ),
        ),
      ],
    ),
  );
}

BoxDecoration _homeCardDecoration() => BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(20),
  boxShadow: [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.06),
      blurRadius: 10,
      offset: const Offset(0, 4),
    ),
  ],
);

class _ZhipuResultsSheet extends StatelessWidget {
  const _ZhipuResultsSheet({
    required this.results,
    required this.scrollController,
  });

  final List<ZhipuGiftRecommendation> results;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
          child: Row(
            children: [
              const Icon(LucideIcons.sparkles, size: 20, color: _HomeColors.brandRed),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'AI 推荐结果',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: _HomeColors.titleDark,
                  ),
                ),
              ),
              GestureDetector(
                onTap: () => Navigator.pop(context),
                child: const Icon(LucideIcons.x, size: 22, color: _HomeColors.secondaryText),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            controller: scrollController,
            padding: const EdgeInsets.all(20),
            itemCount: results.length,
            separatorBuilder: (_, __) => const SizedBox(height: 16),
            itemBuilder: (_, index) {
              final gift = results[index];
              return _ZhipuGiftCard(gift: gift, index: index);
            },
          ),
        ),
      ],
    );
  }
}

class _ZhipuGiftCard extends StatelessWidget {
  const _ZhipuGiftCard({required this.gift, required this.index});

  final ZhipuGiftRecommendation gift;
  final int index;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: _HomeColors.brandRedLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Text(
                  gift.emoji,
                  style: const TextStyle(fontSize: 24),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      gift.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: _HomeColors.titleDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      gift.price,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: _HomeColors.brandRed,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            gift.reason,
            style: const TextStyle(
              fontSize: 14,
              height: 1.5,
              color: _HomeColors.secondaryText,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: gift.tags.map((tag) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: _HomeColors.chipBackground,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                tag,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: _HomeColors.titleDark,
                ),
              ),
            )).toList(),
          ),
        ],
      ),
    );
  }
}
