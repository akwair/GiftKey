import 'package:flutter/material.dart';
import 'package:giftkey/core/giftkey_theme.dart';
import 'package:giftkey/domain/models.dart';

class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
    child: Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: const BoxDecoration(
            color: GiftKeyColors.coral,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        trailing ?? const SizedBox.shrink(),
      ],
    ),
  );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.action});
  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(title, style: Theme.of(context).textTheme.titleMedium),
      ),
      action ?? const SizedBox.shrink(),
    ],
  );
}

class GiftVisual extends StatelessWidget {
  const GiftVisual({super.key, required this.gift, this.height = 116});
  final Gift gift;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    width: double.infinity,
    decoration: BoxDecoration(
      color: Color(gift.colorValue),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Stack(
      children: [
        Positioned(
          right: 18,
          top: 12,
          child: Text(gift.emoji, style: TextStyle(fontSize: height * .48)),
        ),
        Positioned(
          left: 14,
          bottom: 13,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .9),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              gift.tags.first,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    ),
  );
}

class ChoicePill extends StatelessWidget {
  const ChoicePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });
  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) => FilterChip(
    label: Text(label),
    selected: selected,
    showCheckmark: false,
    onSelected: onSelected,
    side: BorderSide(
      color: selected ? GiftKeyColors.coral : Colors.transparent,
    ),
    selectedColor: GiftKeyColors.warmPink,
    backgroundColor: GiftKeyColors.mist,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    labelStyle: TextStyle(
      color: selected ? GiftKeyColors.coralDark : GiftKeyColors.ink,
      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
    ),
  );
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.loading = false,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 52,
    child: FilledButton.icon(
      onPressed: loading ? null : onPressed,
      icon: loading
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Icon(icon, size: 19),
      label: Text(label),
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
  );
}
