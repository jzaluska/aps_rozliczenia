import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/truck.dart';
import '../services/symfonia_pz_service.dart';
import '../state/app_navigation.dart';
import '../state/pz_list_repository.dart';
import '../state/truck_repository.dart';
import '../utils/pz_calculator.dart';
import '../widgets/expressive.dart';
import 'show_truck.dart';

sealed class _QuickJumpEntry {
  const _QuickJumpEntry();
}

class _QuickJumpTruck extends _QuickJumpEntry {
  const _QuickJumpTruck(this.truck);
  final Truck truck;
}

class _QuickJumpPz extends _QuickJumpEntry {
  const _QuickJumpPz(this.item);
  final SymfoniaPzItem item;
}

/// Global desktop command / quick-jump palette (`Ctrl+K`) searching cached
/// trucks and Symfonia PZ records with keyboard navigation.
class QuickJumpDialog extends StatefulWidget {
  const QuickJumpDialog({
    super.key,
    this.trucksOverride,
    this.pzItemsOverride,
  });

  final List<Truck>? trucksOverride;
  final List<SymfoniaPzItem>? pzItemsOverride;

  @override
  State<QuickJumpDialog> createState() => _QuickJumpDialogState();
}

class _QuickJumpDialogState extends State<QuickJumpDialog> {
  final TextEditingController _queryController = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  int _selectedIndex = 0;

  @override
  void dispose() {
    _queryController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  List<_QuickJumpEntry> _buildResults() {
    final trucks = widget.trucksOverride ?? TruckRepository.instance.trucks;
    final pzItems = widget.pzItemsOverride ?? PzListRepository.instance.pzItems;
    final q = _queryController.text.trim().toLowerCase();

    final results = <_QuickJumpEntry>[];

    for (final truck in trucks) {
      if (q.isEmpty ||
          truck.matchesSearch(
            q,
            includeTransportAndNotes: true,
            includePz: true,
          )) {
        results.add(_QuickJumpTruck(truck));
        if (results.length >= 16) break;
      }
    }

    if (q.isNotEmpty) {
      for (final item in pzItems) {
        if (results.length >= 24) break;
        if (item.kod.toLowerCase().contains(q) ||
            item.dostawca.toLowerCase().contains(q) ||
            item.opis.toLowerCase().contains(q)) {
          results.add(_QuickJumpPz(item));
        }
      }
    }

    return results;
  }

  void _activateEntry(_QuickJumpEntry entry) {
    final nav = AppNavigationController.instance;
    Navigator.of(context).pop();
    switch (entry) {
      case _QuickJumpTruck(:final truck):
        showAppDialog(
          context: context,
          builder: (_) => ShowTruckDialog(truckId: truck.id),
        );
      case _QuickJumpPz(:final item):
        nav.openPzForCodes([item.kod]);
    }
  }

  void _openTruckInProfit(Truck truck) {
    Navigator.of(context).pop();
    AppNavigationController.instance.openProfitForTruck(truck.id);
  }

  void _openTruckInPz(Truck truck) {
    final stored = parseStoredPzCodes(truck.nrPz);
    final codes = stored.isNotEmpty
        ? stored
        : PzListRepository.instance.findPzCodesForTruckId(truck.id);
    if (codes.isEmpty) return;
    Navigator.of(context).pop();
    AppNavigationController.instance.openPzForCodes(codes);
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final results = _buildResults();
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      if (results.isNotEmpty) {
        setState(() {
          _selectedIndex = (_selectedIndex + 1) % results.length;
        });
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      if (results.isNotEmpty) {
        setState(() {
          _selectedIndex =
              (_selectedIndex - 1 + results.length) % results.length;
        });
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter) {
      if (results.isNotEmpty) {
        final safeIndex = _selectedIndex.clamp(0, results.length - 1);
        _activateEntry(results[safeIndex]);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final results = _buildResults();
    final safeSelected =
        results.isEmpty ? 0 : _selectedIndex.clamp(0, results.length - 1);

    return AlertDialog(
      title: const ExpressiveDialogHeader(
        icon: Icons.bolt_rounded,
        title: 'Szybkie przejście',
        subtitle: 'Wpisz ID auta, dostawcę, nr rej., towar lub numer PZ (Ctrl+K)',
      ),
      content: ResponsiveDialogContent(
        preferredWidth: 560,
        maxHeightFraction: 0.72,
        child: Focus(
          onKeyEvent: _handleKeyEvent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _queryController,
                focusNode: _inputFocusNode,
                autofocus: true,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Szukaj auta lub dokumentu PZ...',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _queryController.text.isNotEmpty
                      ? IconButton(
                          tooltip: 'Wyczyść',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () {
                            _queryController.clear();
                            setState(() => _selectedIndex = 0);
                          },
                        )
                      : null,
                ),
                onChanged: (_) => setState(() => _selectedIndex = 0),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: results.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            'Brak pasujących aut ani dokumentów PZ.',
                            style: textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: results.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 4),
                        itemBuilder: (context, index) {
                          final entry = results[index];
                          final isSelected = index == safeSelected;
                          return switch (entry) {
                            _QuickJumpTruck(:final truck) => _buildTruckRow(
                                context,
                                scheme,
                                truck,
                                isSelected,
                              ),
                            _QuickJumpPz(:final item) => _buildPzRow(
                                context,
                                scheme,
                                item,
                                isSelected,
                              ),
                          };
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Zamknij (Esc)'),
        ),
      ],
    );
  }

  Widget _buildTruckRow(
    BuildContext context,
    ColorScheme scheme,
    Truck truck,
    bool isSelected,
  ) {
    final storedPz = parseStoredPzCodes(truck.nrPz);
    final hasPz = storedPz.isNotEmpty ||
        PzListRepository.instance.findPzCodesForTruckId(truck.id).isNotEmpty;

    return Material(
      color: isSelected
          ? scheme.primaryContainer.withValues(alpha: 0.45)
          : scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _activateEntry(_QuickJumpTruck(truck)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  truck.id,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: scheme.onPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      truck.dostawca.isNotEmpty
                          ? truck.dostawca
                          : 'Brak dostawcy',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (truck.goodsSummary.isNotEmpty ||
                        truck.nrRejAuta.isNotEmpty)
                      Text(
                        [
                          if (truck.nrRejAuta.trim().isNotEmpty)
                            truck.nrRejAuta.trim(),
                          if (truck.goodsSummary.isNotEmpty) truck.goodsSummary,
                        ].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (hasPz)
                IconButton(
                  tooltip: 'Otwórz w PZ',
                  iconSize: 18,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _openTruckInPz(truck),
                  icon: const Icon(Icons.receipt_long_outlined),
                ),
              if (!truck.anulowane)
                IconButton(
                  tooltip: 'Pokaż w Zysku',
                  iconSize: 18,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _openTruckInProfit(truck),
                  icon: const Icon(Icons.trending_up_rounded),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPzRow(
    BuildContext context,
    ColorScheme scheme,
    SymfoniaPzItem item,
    bool isSelected,
  ) {
    return Material(
      color: isSelected
          ? scheme.secondaryContainer.withValues(alpha: 0.5)
          : scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _activateEntry(_QuickJumpPz(item)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'PZ',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.kod,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (item.dostawca.isNotEmpty || item.opis.isNotEmpty)
                      Text(
                        [
                          if (item.dostawca.isNotEmpty) item.dostawca,
                          if (item.opis.isNotEmpty) item.opis,
                        ].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              Icon(
                Icons.arrow_forward_rounded,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
