import 'package:material_ui/material_ui.dart';

import '../models/truck.dart';
import '../state/app_settings.dart';
import '../utils/formatters.dart';
import '../utils/price_calculator.dart';
import '../utils/profit_calculator.dart';
import '../utils/pz_calculator.dart';
import '../widgets/expressive.dart';

/// Result returned by [SavePzToTruckDialog] when the user confirms saving a PZ average price.
class SavePzSelection {
  const SavePzSelection({
    required this.truck,
    required this.good,
    required this.priceText,
    required this.unit,
    required this.savePzLink,
  });

  final Truck truck;
  final GoodItem good;
  final String priceText;
  final SellingPriceUnit unit;
  final bool savePzLink;
}

/// Dialog prompting the user which truck & product should receive the calculated
/// average selling price, with automatic pre-selection when `trucks.nr_pz` or
/// Symfonia `HM.MG.opis` (single or combined) matches a truck.
class SavePzToTruckDialog extends StatefulWidget {
  const SavePzToTruckDialog({
    super.key,
    required this.trucks,
    required this.pz,
    this.pzDescriptions = const [],
    required this.symfoniaTowar,
    required this.calculatedAverage,
    required this.calculatedQuantity,
  });

  final List<Truck> trucks;
  final String pz;
  final List<String> pzDescriptions;
  final String symfoniaTowar;
  final double calculatedAverage;
  final double calculatedQuantity;

  @override
  State<SavePzToTruckDialog> createState() => _SavePzToTruckDialogState();
}

class _SavePzToTruckDialogState extends State<SavePzToTruckDialog> {
  final TextEditingController _searchController = TextEditingController();
  late final TextEditingController _priceController;
  late final List<String> _activePzCodes;

  late final List<Truck> _eligibleTrucks;
  late final List<Truck> _sortedEligibleTrucks;
  String? _opisSuggestedTruckId;
  Truck? _selectedTruck;
  GoodItem? _selectedGood;
  SellingPriceUnit _unit = SellingPriceUnit.perKg;
  bool _savePzLink = true;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    _eligibleTrucks =
        widget.trucks.where((t) => !t.anulowane).toList(growable: false);
    _priceController = TextEditingController(
      text: floorPzPriceTo2Decimals(widget.calculatedAverage).toStringAsFixed(2),
    );
    _activePzCodes = parseStoredPzCodes(widget.pz);

    final suggestedIdx = suggestTruckIndexForPzDescriptions(
      _eligibleTrucks,
      widget.pzDescriptions,
    );
    if (suggestedIdx != null) {
      _opisSuggestedTruckId = _eligibleTrucks[suggestedIdx].id;
    }

    _sortedEligibleTrucks = List<Truck>.from(_eligibleTrucks)
      ..sort((a, b) {
        final aExact = truckMatchesExactPzSet(a, _activePzCodes);
        final bExact = truckMatchesExactPzSet(b, _activePzCodes);
        if (aExact != bExact) return aExact ? -1 : 1;

        final aAny = truckMatchesAnyPz(a, _activePzCodes);
        final bAny = truckMatchesAnyPz(b, _activePzCodes);
        if (aAny != bAny) return aAny ? -1 : 1;

        final aOpisMatch =
            _opisSuggestedTruckId != null && a.id == _opisSuggestedTruckId;
        final bOpisMatch =
            _opisSuggestedTruckId != null && b.id == _opisSuggestedTruckId;
        if (aOpisMatch != bOpisMatch) return aOpisMatch ? -1 : 1;

        return compareTruckIdsDesc(a.id, b.id);
      });

    // 1. Pre-select a truck already linked to this exact PZ set if present.
    for (final truck in _eligibleTrucks) {
      if (truckMatchesExactPzSet(truck, _activePzCodes)) {
        _selectTruck(truck);
        break;
      }
    }

    // 2. Otherwise pre-select a truck linked to any of the combined PZs.
    if (_selectedTruck == null) {
      for (final truck in _eligibleTrucks) {
        if (truckMatchesAnyPz(truck, _activePzCodes)) {
          _selectTruck(truck);
          break;
        }
      }
    }

    // 3. Otherwise pre-select the truck matched from the Symfonia PZ description(s).
    if (_selectedTruck == null && suggestedIdx != null) {
      _selectTruck(_eligibleTrucks[suggestedIdx]);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  void _selectTruck(Truck truck) {
    _selectedTruck = truck;
    final suggestedIndex =
        suggestGoodIndexForSymfoniaProduct(truck, widget.symfoniaTowar);
    if (suggestedIndex != null && suggestedIndex < truck.goods.length) {
      final good = truck.goods[suggestedIndex];
      _selectedGood = good;
      _unit = SellingPriceUnit.fromStorageKey(good.cenaSprzedazyJednostka);
    } else if (truck.goods.isNotEmpty) {
      _selectedGood = truck.goods.first;
      _unit = SellingPriceUnit.fromStorageKey(
        truck.goods.first.cenaSprzedazyJednostka,
      );
    } else {
      _selectedGood = null;
    }
    _validationError = null;
  }

  List<Truck> _filteredTrucks() {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return _sortedEligibleTrucks;

    return _sortedEligibleTrucks.where((t) {
      return t.id.toLowerCase().contains(query) ||
          t.dostawca.toLowerCase().contains(query) ||
          t.goodsSummary.toLowerCase().contains(query) ||
          t.nrPz.toLowerCase().contains(query);
    }).toList(growable: false);
  }

  void _submit() {
    final truck = _selectedTruck;
    final good = _selectedGood;
    if (truck == null) {
      setState(() => _validationError = 'Wybierz auto z listy.');
      return;
    }
    if (good == null || good.id == null) {
      setState(
        () => _validationError =
            'Wybierz towar na tym aucie (auto musi mieć dodany towar).',
      );
      return;
    }

    final rawPrice = _priceController.text.trim().replaceAll(',', '.');
    final parsed = parseDecimalInput(rawPrice);
    if (parsed <= 0) {
      setState(
        () => _validationError = 'Wpisz poprawną dodatnią cenę sprzedaży.',
      );
      return;
    }

    Navigator.of(context).pop(
      SavePzSelection(
        truck: truck,
        good: good,
        priceText: floorPzPriceTo2Decimals(parsed).toStringAsFixed(2),
        unit: _unit,
        savePzLink: _savePzLink,
      ),
    );
  }

  Widget _buildPill(
    String text, {
    required Color bg,
    required Color fg,
    required TextTheme textTheme,
    FontWeight fontWeight = FontWeight.w700,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: textTheme.labelSmall?.copyWith(
          color: fg,
          fontWeight: fontWeight,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final filteredTrucks = _filteredTrucks();
    final selectedTruck = _selectedTruck;
    final isCombined = _activePzCodes.length > 1;

    final existingTruckPz = selectedTruck?.nrPz.trim() ?? '';
    final String pzLinkSubtitle;
    if (selectedTruck == null) {
      pzLinkSubtitle = isCombined
          ? 'Zapisze informację, które auto odpowiada tym PZ.'
          : 'Zapisze informację, które auto odpowiada tej PZ.';
    } else if (existingTruckPz.isEmpty) {
      pzLinkSubtitle = isCombined
          ? 'Zapamięta numery PZ przy aucie, żeby przy kolejnych towarach wybrać je od razu.'
          : 'Zapamięta numer PZ przy aucie, żeby przy kolejnych towarach wybrać je od razu.';
    } else if (truckMatchesExactPzSet(selectedTruck, _activePzCodes)) {
      pzLinkSubtitle = isCombined
          ? 'To auto jest już powiązane z tymi PZ.'
          : 'To auto jest już powiązane z tą PZ.';
    } else {
      pzLinkSubtitle =
          'To auto ma obecnie wpisane PZ „$existingTruckPz” — zostanie zaktualizowane na „${widget.pz}”.';
    }

    return AlertDialog(
      title: ExpressiveDialogHeader(
        icon: Icons.save_alt_rounded,
        title: 'Zapisz średnią cenę do auta',
        subtitle:
            'PZ: ${widget.pz} · Towar: ${widget.symfoniaTowar} · Ilość: ${formatPzQuantity(widget.calculatedQuantity)}',
      ),
      content: ResponsiveDialogContent(
        preferredWidth: 780,
        maxHeightFraction: 0.90,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Price & unit section
              LayoutBuilder(
                builder: (context, constraints) {
                  final priceField = TextField(
                    controller: _priceController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: const [NumberInputFormatter()],
                    decoration: const InputDecoration(
                      labelText: 'Średnia cena sprzedaży (brutto)',
                      suffixText: 'zł',
                    ),
                  );
                  final unitToggle = SegmentedButton<SellingPriceUnit>(
                    showSelectedIcon: false,
                    style: ButtonStyle(
                      backgroundColor:
                          WidgetStateProperty.resolveWith((states) {
                        if (states.contains(WidgetState.selected)) {
                          return scheme.primary;
                        }
                        return scheme.surfaceContainerHighest
                            .withValues(alpha: 0.45);
                      }),
                      foregroundColor:
                          WidgetStateProperty.resolveWith((states) {
                        if (states.contains(WidgetState.selected)) {
                          return scheme.onPrimary;
                        }
                        return scheme.onSurfaceVariant;
                      }),
                    ),
                    segments: const [
                      ButtonSegment(
                        value: SellingPriceUnit.perKg,
                        label: Text('zł/kg'),
                      ),
                      ButtonSegment(
                        value: SellingPriceUnit.perOp,
                        label: Text('zł/op.'),
                      ),
                    ],
                    selected: {_unit},
                    onSelectionChanged: (s) =>
                        setState(() => _unit = s.first),
                  );

                  if (constraints.maxWidth >= 480) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: priceField),
                        const SizedBox(width: 12),
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: unitToggle,
                        ),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      priceField,
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: unitToggle,
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),

              // Truck selection
              ExpressiveSectionTitle(
                title: '1. Wybierz auto',
                icon: Icons.local_shipping_outlined,
                trailing: selectedTruck != null
                    ? Text(
                        'Wybrano: ${selectedTruck.id}',
                        style: textTheme.labelMedium?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    : null,
              ),
              const SizedBox(height: 8),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _searchController,
                builder: (context, searchVal, _) => TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Szukaj po nr auta, dostawcy, towarze lub PZ...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    isDense: true,
                    suffixIcon: searchVal.text.isNotEmpty
                        ? IconButton(
                            tooltip: 'Wyczyść',
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                            },
                          )
                        : null,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(height: 8),
              Material(
                color: scheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: scheme.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: SizedBox(
                  height: 200,
                  child: filteredTrucks.isEmpty
                      ? Center(
                          child: Text(
                            'Brak pasujących aut.',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView.separated(
                          itemCount: filteredTrucks.length,
                          separatorBuilder: (_, _) => Divider(
                            height: 1,
                            color: scheme.outlineVariant.withValues(alpha: 0.4),
                          ),
                          itemBuilder: (context, index) {
                            final truck = filteredTrucks[index];
                            final isSelected = selectedTruck?.id == truck.id;
                            final matchesExactPz =
                                truckMatchesExactPzSet(truck, _activePzCodes);
                            final matchesAnyPz = !matchesExactPz &&
                                truckMatchesAnyPz(truck, _activePzCodes);
                            final matchesOpis = _opisSuggestedTruckId != null &&
                                truck.id == _opisSuggestedTruckId;
                            final unloading = truck.dataRozladunku != null
                                ? AppFormatters.formatDate(truck.dataRozladunku!)
                                : null;

                            return ListTile(
                              dense: true,
                              selected: isSelected,
                              selectedTileColor: scheme.primaryContainer
                                  .withValues(alpha: 0.55),
                              leading: Icon(
                                isSelected
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_off_rounded,
                                color: isSelected
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                              ),
                              title: Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    truck.id,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (truck.dostawca.isNotEmpty)
                                    Text(
                                      truck.dostawca,
                                      style: TextStyle(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  if (matchesExactPz)
                                    _buildPill(
                                      isCombined ? 'Te PZ' : 'Ta PZ',
                                      bg: scheme.primary,
                                      fg: scheme.onPrimary,
                                      textTheme: textTheme,
                                    )
                                  else if (matchesAnyPz)
                                    _buildPill(
                                      'Powiązana PZ',
                                      bg: scheme.secondaryContainer,
                                      fg: scheme.onSecondaryContainer,
                                      textTheme: textTheme,
                                    )
                                  else if (matchesOpis)
                                    _buildPill(
                                      'Z opisu PZ',
                                      bg: AppSemanticColors.of(context)
                                          .warningContainer,
                                      fg: AppSemanticColors.of(context)
                                          .onWarningContainer,
                                      textTheme: textTheme,
                                    ),
                                  if (!matchesExactPz &&
                                      truck.nrPz.trim().isNotEmpty)
                                    _buildPill(
                                      'PZ: ${truck.nrPz.trim()}',
                                      bg: scheme.surfaceContainerHighest,
                                      fg: scheme.onSurfaceVariant,
                                      textTheme: textTheme,
                                      fontWeight: FontWeight.w500,
                                    ),
                                ],
                              ),
                              subtitle: Text(
                                [
                                  if (truck.goodsSummary.isNotEmpty)
                                    truck.goodsSummary,
                                  if (unloading != null) 'Rozł. $unloading',
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => setState(() => _selectTruck(truck)),
                            );
                          },
                        ),
                ),
              ),

              const SizedBox(height: 16),

              // Good selection
              const ExpressiveSectionTitle(
                title: '2. Wybierz towar na tym aucie',
                icon: Icons.inventory_2_outlined,
              ),
              const SizedBox(height: 8),
              if (selectedTruck == null)
                Text(
                  'Najpierw wybierz auto powyżej.',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                )
              else if (selectedTruck.goods.isEmpty)
                Text(
                  'To auto nie ma jeszcze żadnych pozycji towaru.',
                  style: textTheme.bodySmall?.copyWith(color: scheme.error),
                )
              else
                Column(
                  children: [
                    for (var i = 0; i < selectedTruck.goods.length; i++)
                      _buildGoodOption(
                        good: selectedTruck.goods[i],
                        index: i,
                        count: selectedTruck.goods.length,
                        scheme: scheme,
                        textTheme: textTheme,
                      ),
                  ],
                ),

              const SizedBox(height: 12),

              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _savePzLink,
                onChanged: (v) => setState(() => _savePzLink = v ?? true),
                title: Text(
                  selectedTruck != null
                      ? 'Zapisz powiązanie „${selectedTruck.id} ↔ ${widget.pz}”'
                      : 'Zapisz numer PZ przy wybranym aucie',
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  pzLinkSubtitle,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),

              if (_validationError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _validationError!,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Zapisz'),
        ),
      ],
    );
  }

  Widget _buildGoodOption({
    required GoodItem good,
    required int index,
    required int count,
    required ColorScheme scheme,
    required TextTheme textTheme,
  }) {
    final isSelected = _selectedGood?.id != null
        ? _selectedGood!.id == good.id
        : identical(_selectedGood, good);
    final savedUnit =
        SellingPriceUnit.fromStorageKey(good.cenaSprzedazyJednostka);

    final baseStyle = textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    final detailSpans = <InlineSpan>[];
    void addSeparatorIfNeeded() {
      if (detailSpans.isNotEmpty) {
        detailSpans.add(TextSpan(text: ' · ', style: baseStyle));
      }
    }

    // Packages (highlighted in red only for the selected good when it disagrees with PZ quantity)
    final rawOp = good.iloscOpakowan.trim();
    if (rawOp.isNotEmpty) {
      addSeparatorIfNeeded();
      final formattedOp = formatCompactDecimalText(rawOp);
      final parsedOp = double.tryParse(
        rawOp.replaceAll(' ', '').replaceAll(',', '.'),
      );
      final opMismatch = isSelected &&
          _unit == SellingPriceUnit.perOp &&
          parsedOp != null &&
          widget.calculatedQuantity > 0 &&
          (parsedOp - widget.calculatedQuantity).abs() > 0.01;

      if (opMismatch) {
        detailSpans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Tooltip(
              message:
                  'Niezgodna liczba opakowań (w obliczeniach: ${formatPzQuantity(widget.calculatedQuantity)})',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '$formattedOp op.',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        );
      } else {
        detailSpans.add(TextSpan(text: '$formattedOp op.', style: baseStyle));
      }
    }

    // Kilograms without decimal part unless non-zero fractional digits exist
    final rawKg = good.iloscKg.trim();
    if (rawKg.isNotEmpty) {
      addSeparatorIfNeeded();
      detailSpans.add(
        TextSpan(
          text: '${formatCompactDecimalText(rawKg)} kg',
          style: baseStyle,
        ),
      );
    }

    if (good.cenaPl.trim().isNotEmpty) {
      addSeparatorIfNeeded();
      detailSpans.add(
        TextSpan(
          text:
              'Zakup: ${AppFormatters.formatDecimal(parseDecimalInput(good.cenaPl))} zł/kg',
          style: baseStyle,
        ),
      );
    }

    if (good.cenaSprzedazy.trim().isNotEmpty) {
      addSeparatorIfNeeded();
      detailSpans.add(
        TextSpan(
          text:
              'Obecna sprzedaż: ${AppFormatters.formatDecimal(parseDecimalInput(good.cenaSprzedazy))} ${savedUnit.shortLabel}',
          style: baseStyle?.copyWith(
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: index == count - 1 ? 0 : 4),
      child: Material(
        color: isSelected
            ? scheme.primaryContainer.withValues(alpha: 0.6)
            : scheme.surfaceContainerLow,
        borderRadius: segmentedItemRadius(index, count),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            setState(() {
              _selectedGood = good;
              _unit = SellingPriceUnit.fromStorageKey(
                good.cenaSprzedazyJednostka,
              );
              _validationError = null;
            });
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(
                  isSelected
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                  size: 20,
                  color: isSelected ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (detailSpans.isEmpty)
                        Expanded(
                          child: Text(
                            good.towar.isEmpty ? '(Bez nazwy)' : good.towar,
                            style: textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      else ...[
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 260),
                          child: Text(
                            good.towar.isEmpty ? '(Bez nazwy)' : good.towar,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text.rich(
                            TextSpan(children: detailSpans),
                            textAlign: TextAlign.right,
                          ),
                        ),
                      ],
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
