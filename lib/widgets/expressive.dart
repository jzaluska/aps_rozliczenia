import 'package:material_ui/material_ui.dart';

/// Shared Material 3 Expressive building blocks tailored for desktop clarity:
/// - shape-morphing toggle pills (round -> squircle when selected)
/// - segmented list items (large outer corners, tight inner corners)
/// - consistent dialog headers with tonal icon badges
class ExpressiveDialogHeader extends StatelessWidget {
  const ExpressiveDialogHeader({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.badgeColor,
    this.badgeIconColor,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? badgeColor;
  final Color? badgeIconColor;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: badgeColor ?? scheme.primaryContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            icon,
            color: badgeIconColor ?? scheme.onPrimaryContainer,
            size: 22,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          trailing!,
        ],
      ],
    );
  }
}

/// Shape-morphing toggle button following Material 3 Expressive interaction:
/// resting unselected state is a full pill; selected state morphs into a squircle.
class ExpressiveTogglePill extends StatelessWidget {
  const ExpressiveTogglePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.subtitle,
    this.icon,
    this.selectedColor,
    this.onSelectedColor,
  });

  final String label;
  final String? subtitle;
  final IconData? icon;
  final bool selected;
  final ValueChanged<bool> onSelected;
  final Color? selectedColor;
  final Color? onSelectedColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = selected
        ? (selectedColor ?? scheme.primaryContainer)
        : scheme.surfaceContainerHighest.withValues(alpha: 0.6);
    final fg = selected
        ? (onSelectedColor ?? scheme.onPrimaryContainer)
        : scheme.onSurfaceVariant;
    final radius = BorderRadius.circular(selected ? 14 : 28);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutBack,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: radius,
        border: Border.all(
          color: selected ? Colors.transparent : scheme.outlineVariant,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onSelected(!selected),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: Icon(
                    selected ? Icons.check_circle : (icon ?? Icons.circle_outlined),
                    key: ValueKey(selected),
                    size: 18,
                    color: fg,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          color: fg,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: 11,
                            color: fg.withValues(alpha: 0.8),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Computes asymmetric M3 Expressive corner radius for segmented list cards:
/// outer edges stay strongly rounded (20px) while inner seams are subtle (6px).
BorderRadius segmentedItemRadius(int index, int count) {
  const outer = Radius.circular(20);
  const inner = Radius.circular(6);
  if (count <= 1) return const BorderRadius.all(outer);
  if (index == 0) {
    return const BorderRadius.vertical(top: outer, bottom: inner);
  }
  if (index == count - 1) {
    return const BorderRadius.vertical(top: inner, bottom: outer);
  }
  return const BorderRadius.all(inner);
}

class ExpressiveSectionTitle extends StatelessWidget {
  const ExpressiveSectionTitle({
    super.key,
    required this.title,
    this.icon,
    this.trailing,
  });

  final String title;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 18, color: scheme.primary),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}
