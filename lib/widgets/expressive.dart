import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Opens a modal dialog with a subtle, fast desktop fade + scale entrance
/// that respects system `disableAnimations`.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final disableAnimations = MediaQuery.disableAnimationsOf(context);
  final barrierLabel =
      Localizations.of<MaterialLocalizations>(context, MaterialLocalizations)
              ?.modalBarrierDismissLabel ??
          'Zamknij';

  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: barrierLabel,
    barrierColor: Colors.black54,
    transitionDuration:
        disableAnimations ? Duration.zero : const Duration(milliseconds: 150),
    pageBuilder: (dialogContext, _, _) => builder(dialogContext),
    transitionBuilder: (dialogContext, animation, _, child) {
      if (disableAnimations) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Constrains dialog content cleanly against the active desktop viewport so
/// dialogs remain legible at 1366×768 and 125–150% Windows DPI scaling.
class ResponsiveDialogContent extends StatelessWidget {
  const ResponsiveDialogContent({
    super.key,
    required this.preferredWidth,
    required this.child,
    this.maxHeightFraction = 0.82,
    this.scrollable = false,
  });

  final double preferredWidth;
  final double maxHeightFraction;
  final bool scrollable;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final maxWidth = math.min(
      preferredWidth,
      math.max(280.0, size.width - 48.0),
    );
    final maxHeight = math.max(220.0, size.height * maxHeightFraction);

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: maxWidth,
        maxHeight: maxHeight,
      ),
      child: SizedBox(
        width: maxWidth,
        child: scrollable ? SingleChildScrollView(child: child) : child,
      ),
    );
  }
}

/// Consistent page header with a 46×46 tonal icon badge, title, optional
/// subtitle, and responsive trailing actions / search controls.
class ExpressivePageHeader extends StatelessWidget {
  const ExpressivePageHeader({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.bottom,
    this.padding = const EdgeInsets.fromLTRB(24, 18, 24, 12),
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? bottom;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final titleBlock = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            icon,
            color: scheme.onPrimaryContainer,
            size: 24,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (trailing == null)
            titleBlock
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 760;
                if (compact) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      titleBlock,
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: trailing!,
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: titleBlock),
                    const SizedBox(width: 14),
                    trailing!,
                  ],
                );
              },
            ),
          if (bottom != null) ...[
            const SizedBox(height: 12),
            bottom!,
          ],
        ],
      ),
    );
  }
}

/// Applies a single subtle, smoothly fading accent ring around a target card
/// or panel immediately after a cross-tab contextual jump (e.g. "Pokaż w Zysku").
class ArrivalHighlightWrapper extends StatefulWidget {
  const ArrivalHighlightWrapper({
    super.key,
    required this.highlightToken,
    required this.active,
    required this.borderRadius,
    required this.child,
  });

  final int highlightToken;
  final bool active;
  final BorderRadius borderRadius;
  final Widget child;

  @override
  State<ArrivalHighlightWrapper> createState() =>
      _ArrivalHighlightWrapperState();
}

class _ArrivalHighlightWrapperState extends State<ArrivalHighlightWrapper>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeOut;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _fadeOut = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    if (widget.active && widget.highlightToken > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _trigger();
      });
    }
  }

  @override
  void didUpdateWidget(covariant ArrivalHighlightWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active &&
        widget.highlightToken > 0 &&
        (widget.highlightToken != oldWidget.highlightToken || !oldWidget.active)) {
      _trigger();
    }
  }

  void _trigger() {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: _fadeOut,
      builder: (context, child) {
        final strength = _controller.isAnimating
            ? (1.0 - _fadeOut.value).clamp(0.0, 1.0)
            : 0.0;
        if (strength <= 0.001) return child!;
        return DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: widget.borderRadius,
            color: scheme.primary.withValues(alpha: 0.06 * strength),
            border: Border.all(
              color: scheme.primary.withValues(alpha: 0.72 * strength),
              width: 2.0,
            ),
          ),
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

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
    this.enabled = true,
    this.compact = false,
  });

  final String label;
  final String? subtitle;
  final IconData? icon;
  final bool selected;
  final ValueChanged<bool> onSelected;
  final Color? selectedColor;
  final Color? onSelectedColor;
  final bool enabled;
  final bool compact;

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

    return Opacity(
      opacity: enabled ? 1.0 : 0.55,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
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
            onTap: enabled ? () => onSelected(!selected) : null,
            child: Padding(
              padding: compact
                  ? const EdgeInsets.symmetric(horizontal: 11, vertical: 9)
                  : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 160),
                    child: Icon(
                      selected
                          ? Icons.check_circle
                          : (icon ?? Icons.circle_outlined),
                      key: ValueKey(selected),
                      size: compact ? 16 : 18,
                      color: fg,
                    ),
                  ),
                  SizedBox(width: compact ? 6 : 8),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          maxLines: compact ? 1 : null,
                          overflow: compact ? TextOverflow.ellipsis : null,
                          style: TextStyle(
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                            color: fg,
                          ),
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle!,
                            maxLines: compact ? 1 : null,
                            overflow: compact ? TextOverflow.ellipsis : null,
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
