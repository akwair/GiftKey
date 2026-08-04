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

    return Column(
      children: [
        _StickyHeader(
          onSearchTap: () => _info(context, '搜索', '个人中心搜索功能即将上线。'),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
            children: [
              _ProfileSummary(
                historyCount: local.history.length,
                onEditTap: () =>
                    _info(context, '编辑资料', '后续可以在这里修改头像、昵称和个人偏好。'),
              ),
              const SizedBox(height: 24),
              _StatsRow(
                favoritesCount: favorites.length,
                remindersCount: local.reminders.length,
                onFavoritesTap: () =>
                    _info(context, '我的收藏', '已收藏的礼物会集中展示在这里。'),
                onRemindersTap: () => _addReminder(context, ref),
              ),
              const SizedBox(height: 24),
              _buildFavoritesSection(context, favorites),
              const SizedBox(height: 24),
              _buildRemindersSection(context, ref, local.reminders),
              const SizedBox(height: 24),
              _buildMenuSections(context),
              const SizedBox(height: 24),
              _buildLogoutButton(context),
              const SizedBox(height: 20),
              _buildFooterBrand(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFavoritesSection(BuildContext context, List<Gift> favorites) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
          const _EmptyAction(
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
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, index) {
                final gift = favorites[index];
                return SizedBox(
                  width: 150,
                  child: _CardContainer(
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
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildRemindersSection(
    BuildContext context,
    WidgetRef ref,
    List<Reminder> reminders,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: '重要日期',
          action: IconButton(
            onPressed: () => _addReminder(context, ref),
            tooltip: '添加重要日期',
            icon: const Icon(LucideIcons.plus, size: 19),
          ),
        ),
        const SizedBox(height: 8),
        if (reminders.isEmpty)
          InkWell(
            onTap: () => _addReminder(context, ref),
            borderRadius: BorderRadius.circular(18),
            child: const _EmptyAction(
              icon: LucideIcons.bell,
              title: '添加第一个提醒',
              detail: '在重要日期前一天，留出准备礼物的时间。',
            ),
          )
        else
          ...reminders.map(
            (reminder) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _CardContainer(
                child: ListTile(
                  leading: Container(
                    width: 42,
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: GiftKeyColors.warmPink,
                      borderRadius: BorderRadius.circular(12),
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
          ),
      ],
    );
  }

  Widget _buildMenuSections(BuildContext context) {
    return Column(
      children: [
        _CardContainer(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _MenuRow(
                icon: LucideIcons.bookmark,
                title: '我的收藏',
                iconColor: GiftKeyColors.coral,
                onTap: () => _info(context, '我的收藏', '已收藏的礼物会集中展示在这里。'),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 60),
                child: Divider(height: 0.5, color: Colors.grey.shade300),
              ),
              _MenuRow(
                icon: LucideIcons.calendarClock,
                title: '重要日子',
                iconColor: GiftKeyColors.amber,
                onTap: () =>
                    _info(context, '重要日子', '生日、纪念日、节日提醒功能即将上线。'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _CardContainer(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _MenuRow(
                icon: LucideIcons.sparkles,
                title: '偏好设置',
                iconColor: const Color(0xFF5959EB),
                onTap: () =>
                    _info(context, '偏好设置', '可设置预算偏好、风格偏好和提醒方式。'),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 60),
                child: Divider(height: 0.5, color: Colors.grey.shade300),
              ),
              _MenuRow(
                icon: LucideIcons.info,
                title: '关于 GiftKey',
                iconColor: Colors.grey,
                onTap: () => _info(
                  context,
                  '关于 GiftKey',
                  'GiftKey · Thoughtful Precision · Since 2024',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLogoutButton(BuildContext context) {
    return GestureDetector(
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('退出登录'),
          content: const Text('当前仅为演示页面，暂未接入真实账号系统。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              style: TextButton.styleFrom(foregroundColor: GiftKeyColors.coral),
              child: const Text('退出'),
            ),
          ],
        ),
      ),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 17),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: const Center(
          child: Text(
            '退出登录',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: GiftKeyColors.coral,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFooterBrand() {
    return Column(
      children: [
        const SizedBox(height: 10),
        Icon(
          LucideIcons.scanSearch,
          size: 30,
          color: Colors.grey.withOpacity(0.55),
        ),
        const SizedBox(height: 8),
        Text(
          'Thoughtful Precision · Since 2024',
          style: TextStyle(
            fontSize: 12,
            color: Colors.grey.withOpacity(0.72),
          ),
        ),
        const SizedBox(height: 8),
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

class _StickyHeader extends StatelessWidget {
  const _StickyHeader({required this.onSearchTap});
  final VoidCallback onSearchTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: GiftKeyColors.porcelain,
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 10,
        left: 20,
        right: 20,
        bottom: 14,
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              color: GiftKeyColors.coral,
              shape: BoxShape.circle,
            ),
            child: const Center(
              child: Text(
                'RK',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '个人中心',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: GiftKeyColors.coral,
            ),
          ),
          const Spacer(),
          GestureDetector(
            onTap: onSearchTap,
            child: const Icon(LucideIcons.search, size: 20),
          ),
        ],
      ),
    );
  }
}

class _ProfileSummary extends StatelessWidget {
  const _ProfileSummary({
    required this.historyCount,
    required this.onEditTap,
  });
  final int historyCount;
  final VoidCallback onEditTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 6),
        Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: const BoxDecoration(
                color: Color(0xFFF05959),
                shape: BoxShape.circle,
              ),
            ),
            Positioned(
              right: -2,
              bottom: -2,
              child: GestureDetector(
                onTap: onEditTap,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: GiftKeyColors.coral,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: const Icon(
                    Icons.edit,
                    color: Colors.white,
                    size: 15,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Text(
          '林深见鹿',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: GiftKeyColors.ink,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '已为您推荐 $historyCount 次礼物',
          style: TextStyle(
            fontSize: 14,
            color: Colors.grey.shade600,
          ),
        ),
      ],
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({
    required this.favoritesCount,
    required this.remindersCount,
    required this.onFavoritesTap,
    required this.onRemindersTap,
  });
  final int favoritesCount;
  final int remindersCount;
  final VoidCallback onFavoritesTap;
  final VoidCallback onRemindersTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _StatCard(
            icon: LucideIcons.heart,
            title: '收藏礼物',
            value: '$favoritesCount 件',
            tint: GiftKeyColors.coral,
            onTap: onFavoritesTap,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: _StatCard(
            icon: LucideIcons.calendarDays,
            title: '重要日子',
            value: '$remindersCount 个',
            tint: Colors.grey,
            onTap: onRemindersTap,
          ),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.tint,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String value;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.72),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 12,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: tint.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 20, color: tint),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: GiftKeyColors.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: tint,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CardContainer extends StatelessWidget {
  const _CardContainer({required this.child, this.padding});
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: padding ?? const EdgeInsets.all(12),
      child: child,
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.title,
    required this.iconColor,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final Color iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: iconColor.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 17, color: iconColor),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: GiftKeyColors.ink,
                ),
              ),
            ),
            Icon(
              LucideIcons.chevronRight,
              size: 14,
              color: Colors.grey.withOpacity(0.55),
            ),
          ],
        ),
      ),
    );
  }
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
      borderRadius: BorderRadius.circular(18),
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
