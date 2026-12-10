import 'package:material_ui/material_ui.dart';

import '../models/truck.dart';
import '../state/truck_repository.dart';
import '../widgets/calendar_widget.dart';

/// Full-screen unloading calendar view with a status color legend.
class CalendarPanel extends StatelessWidget {
  const CalendarPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final repo = TruckRepository.instance;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Text(
                'Kalendarz rozładunków',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: TruckStatus.values
                      .map((s) => _StatusLegendChip(status: s))
                      .toList(),
                ),
              ),
              ListenableBuilder(
                listenable: repo,
                builder: (context, _) => IconButton.filledTonal(
                  tooltip: 'Odśwież (F5)',
                  onPressed: repo.isLoading ? null : () => repo.refresh(),
                  icon: repo.isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: scheme.outlineVariant),
        const Expanded(
          child: Padding(
            padding: EdgeInsets.all(12),
            child: Card(
              clipBehavior: Clip.antiAlias,
              margin: EdgeInsets.zero,
              child: CalendarWidget(appointmentDisplayCount: 4),
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusLegendChip extends StatelessWidget {
  const _StatusLegendChip({required this.status});

  final TruckStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Chip(
      visualDensity: VisualDensity.compact,
      side: BorderSide.none,
      backgroundColor: status.containerColor(scheme),
      avatar: Icon(status.icon, size: 15, color: status.onContainerColor(scheme)),
      label: Text(
        status.label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: status.onContainerColor(scheme),
        ),
      ),
    );
  }
}
