import 'package:material_ui/material_ui.dart';

import '../dialogs/show_truck.dart';
import '../models/truck.dart';
import '../state/app_navigation.dart';
import '../state/pz_list_repository.dart';
import '../utils/pz_calculator.dart';
import 'expressive.dart';

enum _TruckContextAction { edit, openPz, openProfit }

/// Opens the `PZ` tab for [truck], immediately reusing linked `nrPz` codes or
/// cached Symfonia PZ matches, and otherwise queueing [truck.id] so `PzPage`
/// resolves the matching PZ from Symfonia automatically.
void openTruckInPz(Truck truck) {
  final stored = parseStoredPzCodes(truck.nrPz);
  final matched = stored.isNotEmpty
      ? stored
      : PzListRepository.instance.findPzCodesForTruckId(truck.id);
  AppNavigationController.instance.openPzForTruckId(
    truck.id,
    knownPzCodes: matched,
  );
}

/// Wraps a truck card so right-clicking (secondary tap) opens a desktop context
/// menu with `"Edytuj"` (optional), `"Otwórz w PZ"`, and `"Otwórz w Zysku"`.
class TruckContextMenuRegion extends StatelessWidget {
  const TruckContextMenuRegion({
    super.key,
    required this.truck,
    required this.child,
    this.showEdit = true,
    this.enabled = true,
    this.onEdit,
    this.onOpenPz,
    this.onOpenProfit,
  });

  final Truck truck;
  final Widget child;
  final bool showEdit;
  final bool enabled;
  final VoidCallback? onEdit;
  final VoidCallback? onOpenPz;
  final VoidCallback? onOpenProfit;

  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final overlay =
        Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    final overlaySize = overlay?.size ?? MediaQuery.sizeOf(context);
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
      Offset.zero & overlaySize,
    );

    final scheme = Theme.of(context).colorScheme;
    final items = <PopupMenuEntry<_TruckContextAction>>[
      if (showEdit)
        PopupMenuItem<_TruckContextAction>(
          value: _TruckContextAction.edit,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.edit_outlined, size: 18, color: scheme.onSurface),
              const SizedBox(width: 10),
              const Text('Edytuj'),
            ],
          ),
        ),
      PopupMenuItem<_TruckContextAction>(
        value: _TruckContextAction.openPz,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.receipt_long_outlined, size: 18, color: scheme.onSurface),
            const SizedBox(width: 10),
            const Text('Otwórz w PZ'),
          ],
        ),
      ),
      PopupMenuItem<_TruckContextAction>(
        value: _TruckContextAction.openProfit,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.trending_up_rounded, size: 18, color: scheme.onSurface),
            const SizedBox(width: 10),
            const Text('Otwórz w Zysku'),
          ],
        ),
      ),
    ];

    final selected = await showMenu<_TruckContextAction>(
      context: context,
      position: position,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      items: items,
    );
    if (selected == null || !context.mounted) return;

    switch (selected) {
      case _TruckContextAction.edit:
        if (onEdit != null) {
          onEdit!();
        } else {
          showAppDialog(
            context: context,
            builder: (_) => ShowTruckDialog(truckId: truck.id),
          );
        }
      case _TruckContextAction.openPz:
        if (onOpenPz != null) {
          onOpenPz!();
        } else {
          openTruckInPz(truck);
        }
      case _TruckContextAction.openProfit:
        if (onOpenProfit != null) {
          onOpenProfit!();
        } else {
          AppNavigationController.instance.openProfitForTruck(truck.id);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapDown: (details) =>
          _showContextMenu(context, details.globalPosition),
      child: child,
    );
  }
}
