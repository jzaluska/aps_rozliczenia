import 'package:material_ui/material_ui.dart';

import '../state/app_navigation.dart';

/// Shared centered error card for MySQL connection failures across pages.
class DatabaseErrorView extends StatelessWidget {
  const DatabaseErrorView({
    super.key,
    required this.message,
    required this.onRetry,
    this.onOpenSettings,
    this.showSettingsButton = true,
    this.title = 'Błąd połączenia z bazą danych',
    this.selectableMessage = false,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onOpenSettings;
  final bool showSettingsButton;
  final bool selectableMessage;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_outlined, size: 46, color: scheme.error),
            const SizedBox(height: 12),
            Text(
              title,
              style: textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            if (selectableMessage)
              SelectableText(
                message,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
                textAlign: TextAlign.center,
              )
            else
              Text(
                message,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
                textAlign: TextAlign.center,
              ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Spróbuj ponownie'),
                ),
                if (showSettingsButton)
                  FilledButton.tonalIcon(
                    onPressed: onOpenSettings ??
                        AppNavigationController.instance.openSettings,
                    icon: const Icon(Icons.settings_outlined),
                    label: const Text('Konfiguruj bazę danych'),
                  ),
              ],
            ),
          ],
        ),
      ),
      ),
    );
  }
}

/// Shared centered empty-state placeholder used across list, board, and report views.
class EmptyStateView extends StatelessWidget {
  const EmptyStateView({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 52,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: textTheme.titleMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                ),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 14),
              action!,
            ],
          ],
        ),
      ),
      ),
    );
  }
}
