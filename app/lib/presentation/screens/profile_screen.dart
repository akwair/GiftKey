import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:giftkey/application/app_controller.dart';
import 'package:giftkey/core/giftkey_theme.dart';
import 'package:giftkey/data/gift_catalog.dart';
import 'package:giftkey/domain/models.dart';
import 'package:giftkey/presentation/widgets/common.dart';
import 'package:giftkey/services/notification_service.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _addReminder(BuildContext context, WidgetRef ref) async {
    final nameController = TextEditingController();
    DateTime selected = DateTime.now().add(const Duration(days: 14));
    final saved = await showDialog<Reminder>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('添加重要日期'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                autofocus: true,
                decoration: const InputDecoration(labelText: '例如：妈妈生日'),
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.calendarDays),
                title: const Text('日期'),
                subtitle: Text(DateFormat('yyyy 年 M 月 d 日').format(selected)),
                onTap: () async {
                  final date = await showDatePicker(
                    context: context,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 3650)),
                    initialDate: selected,
                  );
                  if (date != null) setDialogState(() => selected = date);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                if (nameController.text.trim().isEmpty) return;
                Navigator.pop(
                  dialogContext,
                  Reminder(
                    id: const Uuid().v4(),
                    name: nameController.text.trim(),
                    date: selected,
                  ),
                );
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    nameController.dispose();
    if (saved == null || !context.mounted) return;
    await ref.read(appControllerProvider.notifier).saveReminder(saved);
    var scheduled = false;
    try {
      scheduled = await NotificationService.instance.scheduleReminder(
        id: saved.id.hashCode & 0x7fffffff,
        name: saved.name,
        date: saved.date,
      );
    } catch (_) {}
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            scheduled ? '已保存，并将在前一天提醒你' : '日期已保存；通知未开启，可稍后在系统设置中允许',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final local = ref.watch(
      appControllerProvider.select((state) => state.local),
    );
    final favorites = giftCatalog
        .where((gift) => local.favoriteGiftIds.contains(gift.id))
        .toList();
    return ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        const PageHeader(
          title: '个人中心',
          trailing: Icon(LucideIcons.settings, size: 20),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  const CircleAvatar(
                    radius: 38,
                    backgroundColor: GiftKeyColors.coral,
                    child: Text(
                      'GK',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Positioned(
                    right: -3,
                    bottom: -2,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: const BoxDecoration(
                        color: GiftKeyColors.ink,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.edit,
                        color: Colors.white,
                        size: 13,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text('认真挑礼物的人', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 3),
              Text(
                '已经积累 ${local.history.length} 条推荐灵感',
                style: const TextStyle(color: Colors.black54),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: _StatBlock(
                      icon: LucideIcons.heart,
                      label: '收藏礼物',
                      value: '${favorites.length} 件',
                      color: GiftKeyColors.coralDark,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StatBlock(
                      icon: LucideIcons.calendarDays,
                      label: '重要日子',
                      value: '${local.reminders.length} 个',
                      color: GiftKeyColors.amber,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              SectionHeader(
                title: '收藏礼物',
                action: favorites.isEmpty
                    ? null
                    : Text(
                        '${favorites.length} 件',
                        style: const TextStyle(color: Colors.black45),
                      ),
              ),
              const SizedBox(height: 10),
              if (favorites.isEmpty)
                _EmptyAction(
                  icon: LucideIcons.bookmark,
                  title: '还没有收藏',
                  detail: '生成推荐后，把最有感觉的礼物留在这里。',
                )
              else
                SizedBox(
                  height: 164,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: favorites.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (_, index) {
                      final gift = favorites[index];
                      return SizedBox(
                        width: 150,
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(9),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                GiftVisual(gift: gift, height: 90),
                                const SizedBox(height: 7),
                                Text(
                                  gift.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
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
              const SizedBox(height: 22),
              SectionHeader(
                title: '重要日期',
                action: IconButton(
                  onPressed: () => _addReminder(context, ref),
                  tooltip: '添加重要日期',
                  icon: const Icon(LucideIcons.plus, size: 19),
                ),
              ),
              const SizedBox(height: 8),
              if (local.reminders.isEmpty)
                InkWell(
                  onTap: () => _addReminder(context, ref),
                  borderRadius: BorderRadius.circular(8),
                  child: const _EmptyAction(
                    icon: LucideIcons.bell,
                    title: '添加第一个提醒',
                    detail: '在重要日期前一天，留出准备礼物的时间。',
                  ),
                )
              else
                ...local.reminders.map(
                  (reminder) => Card(
                    child: ListTile(
                      leading: Container(
                        width: 42,
                        height: 42,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: GiftKeyColors.warmPink,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${reminder.date.day}',
                          style: const TextStyle(
                            color: GiftKeyColors.coralDark,
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                          ),
                        ),
                      ),
                      title: Text(
                        reminder.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        DateFormat('yyyy 年 M 月 d 日').format(reminder.date),
                      ),
                      trailing: const Icon(LucideIcons.bell, size: 18),
                    ),
                  ),
                ),
              const SizedBox(height: 22),
              Card(
                child: Column(
                  children: [
                    _MenuTile(
                      icon: LucideIcons.settings,
                      title: '偏好设置',
                      onTap: () =>
                          _info(context, '偏好设置', '后续推荐会优先参考你常选的预算、场景和礼物风格。'),
                    ),
                    const Divider(height: 1, indent: 52),
                    _MenuTile(
                      icon: LucideIcons.info,
                      title: '关于 GiftKey',
                      onTap: () => _info(
                        context,
                        '关于 GiftKey',
                        'GiftKey 0.1.0\n为每一份心意找到更准确的表达。',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _info(BuildContext context, String title, String body) {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }
}

class _StatBlock extends StatelessWidget {
  const _StatBlock({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 21),
        const SizedBox(height: 15),
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Colors.black54),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(color: color),
        ),
      ],
    ),
  );
}

class _EmptyAction extends StatelessWidget {
  const _EmptyAction({
    required this.icon,
    required this.title,
    required this.detail,
  });
  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: GiftKeyColors.mist,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      children: [
        Icon(icon, color: GiftKeyColors.coralDark),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text(
                detail,
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.icon,
    required this.title,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, size: 20, color: GiftKeyColors.coralDark),
    title: Text(title),
    trailing: const Icon(LucideIcons.chevronRight, size: 18),
    onTap: onTap,
  );
}
