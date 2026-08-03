import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:giftkey/application/app_controller.dart';
import 'package:giftkey/core/giftkey_theme.dart';
import 'package:giftkey/domain/models.dart';
import 'package:giftkey/presentation/widgets/common.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

class StoryEditorScreen extends ConsumerStatefulWidget {
  const StoryEditorScreen({super.key});

  @override
  ConsumerState<StoryEditorScreen> createState() => _StoryEditorScreenState();
}

class _StoryEditorScreenState extends ConsumerState<StoryEditorScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  String _tag = '生日惊喜';
  String? _imagePath;
  bool _polishing = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 82,
      maxWidth: 1600,
    );
    if (image != null && mounted) setState(() => _imagePath = image.path);
  }

  Future<void> _polish() async {
    if (_title.text.trim().isEmpty || _body.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('先写下标题和故事，再让 AI 帮你润色')));
      return;
    }
    setState(() => _polishing = true);
    try {
      final result = await ref
          .read(appControllerProvider.notifier)
          .polishStory(title: _title.text.trim(), body: _body.text.trim());
      if (!mounted) return;
      _title.text = result.title;
      _body.text = result.body;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已生成润色稿，你仍可继续修改')));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('AI 润色暂时不可用，原稿已保留')));
      }
    } finally {
      if (mounted) {
        setState(() => _polishing = false);
      }
    }
  }

  Future<void> _publish() async {
    if (_title.text.trim().isEmpty || _body.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('标题和故事内容不能为空')));
      return;
    }
    await ref
        .read(appControllerProvider.notifier)
        .publishStory(
          Story(
            id: const Uuid().v4(),
            title: _title.text.trim(),
            body: _body.text.trim(),
            tags: [_tag],
            imagePath: _imagePath,
            createdAt: DateTime.now(),
          ),
        );
    if (mounted) {
      context.pop();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('故事已发布到本机社区')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: GiftKeyColors.porcelain,
      leading: TextButton(onPressed: context.pop, child: const Text('取消')),
      leadingWidth: 66,
      title: const Text('发布故事'),
      actions: [TextButton(onPressed: _publish, child: const Text('发布'))],
    ),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
      children: [
        InkWell(
          onTap: _pickImage,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            height: 190,
            decoration: BoxDecoration(
              color: GiftKeyColors.mist,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: GiftKeyColors.coral.withValues(alpha: .35),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  LucideIcons.camera,
                  size: 34,
                  color: GiftKeyColors.coralDark,
                ),
                const SizedBox(height: 9),
                Text(
                  _imagePath == null ? '添加一张礼物照片' : '已选择照片，点击可更换',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                const Text(
                  '照片仅保存在当前设备',
                  style: TextStyle(fontSize: 12, color: Colors.black45),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _title,
          maxLength: 80,
          decoration: const InputDecoration(
            hintText: '给故事起一个名字…',
            counterText: '',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _body,
          minLines: 7,
          maxLines: 14,
          maxLength: 4000,
          decoration: const InputDecoration(hintText: '写下挑选礼物、送出礼物和收到回应的过程…'),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: GiftKeyColors.warmPink,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              const Icon(
                LucideIcons.wandSparkles,
                color: GiftKeyColors.coralDark,
              ),
              const SizedBox(width: 10),
              const Expanded(child: Text('AI 只会生成一份新草稿，不会直接覆盖或发布。')),
              TextButton(
                onPressed: _polishing ? null : _polish,
                child: Text(_polishing ? '润色中' : '润色'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const SectionHeader(title: '选择话题'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: ['生日惊喜', '职场晋升', '周年纪念', '日常心意']
              .map(
                (tag) => ChoicePill(
                  label: tag,
                  selected: _tag == tag,
                  onSelected: (_) => setState(() => _tag = tag),
                ),
              )
              .toList(),
        ),
      ],
    ),
  );
}
