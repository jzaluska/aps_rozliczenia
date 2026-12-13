import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../dialogs/show_truck.dart';
import '../utils/formatters.dart';
import 'expressive.dart';
import 'produce_icon.dart';

/// Interactive table cell supporting clipboard copy, truck detail popup on ID,
/// boolean checkboxes, produce icon rendering, calculator price badges, and
/// hover-revealed inline editing for desktop.
class CustomCellWidget extends StatefulWidget {
  const CustomCellWidget({
    required this.data,
    required this.columnName,
    required this.rowId,
    required this.onEdit,
    this.useProduceIcons = false,
    this.isCancelled = false,
    super.key,
  });

  final String data;
  final String columnName;
  final String rowId;
  final VoidCallback onEdit;
  final bool useProduceIcons;
  final bool isCancelled;

  @override
  State<CustomCellWidget> createState() => _CustomCellWidgetState();
}

class _CustomCellWidgetState extends State<CustomCellWidget> {
  bool _isHovered = false;
  late bool _isChecked;

  static const Set<String> _tabularColumns = {
    'id',
    'data_zaladunku',
    'data_rozladunku',
    'stawka_za_fracht_euro',
    'koszt_agencji',
    'ilosc_palet',
    'ilosc_kg_w_op',
    'ilosc_opakowan',
    'ilosc_kg',
    'ilosc_kg_auto',
    'cena',
    'kurs_eur',
    'cena_pl',
    'cena_opakowanie',
  };

  bool get _isBoolColumn => AppFormatters.boolColumns.contains(widget.columnName);
  bool get _isCalculatedPriceColumn =>
      widget.columnName == 'cena_pl' || widget.columnName == 'cena_opakowanie';
  bool get _useTabularFigures => _tabularColumns.contains(widget.columnName);

  @override
  void initState() {
    super.initState();
    _isChecked = widget.data == '1';
  }

  @override
  void didUpdateWidget(covariant CustomCellWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data && _isBoolColumn) {
      _isChecked = widget.data == '1';
    }
  }

  String _formatPolishPrice(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final parsed = double.tryParse(trimmed.replaceAll(',', '.'));
    if (parsed == null) return trimmed;
    return '${parsed.toStringAsFixed(2).replaceAll('.', ',')} zł';
  }

  Widget _buildCalculatedPriceCell(BuildContext context, ColorScheme scheme) {
    final isPrimaryPrice = widget.columnName == 'cena_pl';
    final formatted = _formatPolishPrice(widget.data);
    final hasValue = formatted.isNotEmpty;
    final cancelled = widget.isCancelled;

    final bgColor = cancelled
        ? (hasValue
            ? scheme.surfaceContainerHighest.withValues(alpha: 0.65)
            : Colors.transparent)
        : hasValue
            ? (isPrimaryPrice
                ? scheme.primaryContainer.withValues(alpha: _isHovered ? 0.95 : 0.7)
                : scheme.secondaryContainer.withValues(alpha: _isHovered ? 0.9 : 0.6))
            : (_isHovered
                ? scheme.primaryContainer.withValues(alpha: 0.45)
                : Colors.transparent);
    final fgColor = cancelled
        ? scheme.onSurfaceVariant.withValues(alpha: 0.62)
        : hasValue
            ? (isPrimaryPrice ? scheme.onPrimaryContainer : scheme.onSecondaryContainer)
            : (_isHovered ? scheme.primary : scheme.onSurfaceVariant);

    return Tooltip(
      message: hasValue
          ? '$formatted — kliknij, aby otworzyć kalkulator rozliczenia auta'
          : 'Kliknij, aby obliczyć ceny dla auta ${widget.rowId}',
      waitDuration: const Duration(milliseconds: 300),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Material(
            color: bgColor,
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              hoverColor: scheme.primary.withValues(alpha: 0.08),
              splashColor: scheme.primary.withValues(alpha: 0.18),
              onTap: widget.onEdit,
              child: Container(
                width: double.infinity,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: hasValue
                        ? Colors.transparent
                        : scheme.outlineVariant.withValues(
                            alpha: _isHovered ? 0.9 : 0.45,
                          ),
                  ),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!hasValue && isPrimaryPrice) ...[
                        Icon(Icons.calculate_outlined, size: 14, color: fgColor),
                        const SizedBox(width: 4),
                        Text(
                          'Oblicz',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: fgColor,
                          ),
                        ),
                      ] else if (!hasValue) ...[
                        Text(
                          '—',
                          style: TextStyle(fontSize: 12, color: fgColor),
                        ),
                      ] else ...[
                        Text(
                          formatted,
                          style: TextStyle(
                            fontSize: isPrimaryPrice ? 13 : 12.5,
                            fontWeight:
                                isPrimaryPrice ? FontWeight.w700 : FontWeight.w600,
                            color: fgColor,
                          ),
                        ),
                        if (_isHovered) ...[
                          const SizedBox(width: 4),
                          Icon(Icons.calculate_outlined, size: 14, color: fgColor),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInnerDisplay(ColorScheme scheme, String displayData, bool isId, bool isNotes) {
    final cancelled = widget.isCancelled;
    if (widget.useProduceIcons && widget.columnName == 'towar') {
      final types = resolveProduceTypes(displayData);
      if (types.isNotEmpty) {
        final iconsRow = FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < types.length; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                ProduceIcon(type: types[i], size: 22),
              ],
            ],
          ),
        );
        return cancelled ? Opacity(opacity: 0.4, child: iconsRow) : iconsRow;
      }
    }

    final mutedColor = scheme.onSurfaceVariant.withValues(alpha: 0.65);
    final tabular =
        _useTabularFigures ? const [FontFeature.tabularFigures()] : null;

    return Text(
      displayData,
      textAlign: TextAlign.center,
      maxLines: isNotes ? 3 : 2,
      overflow: TextOverflow.ellipsis,
      style: cancelled
          ? TextStyle(
              fontWeight: isId ? FontWeight.w600 : null,
              color: mutedColor,
              decoration: isId ? TextDecoration.lineThrough : null,
              decorationColor: mutedColor,
              fontFeatures: tabular,
            )
          : (isId
              ? TextStyle(
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                  fontFeatures: tabular,
                )
              : (tabular != null ? TextStyle(fontFeatures: tabular) : null)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final displayData = AppFormatters.formatCellValue(widget.columnName, widget.data);

    if (_isBoolColumn) {
      final checkbox = Checkbox(
        value: _isChecked,
        onChanged: (bool? value) {
          setState(() => _isChecked = value ?? false);
          widget.onEdit();
        },
      );
      return Material(
        type: MaterialType.transparency,
        child: Center(
          child: widget.isCancelled
              ? Opacity(opacity: 0.48, child: checkbox)
              : checkbox,
        ),
      );
    }

    if (_isCalculatedPriceColumn) {
      return _buildCalculatedPriceCell(context, scheme);
    }

    final isId = widget.columnName == 'id';
    final isNotes = widget.columnName == 'uwagi';
    const tooltipColumns = {'uwagi', 'towar', 'nr_rej_auta'};

    final cellContent = MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            // Local transparent Material ensures InkWell hover/ripple paints above
            // DataRow2's opaque alternating background color.
            child: Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                hoverColor: scheme.primary.withValues(alpha: 0.10),
                highlightColor: scheme.primary.withValues(alpha: 0.14),
                splashColor: scheme.primary.withValues(alpha: 0.22),
                onTap: () {
                  if (isId) {
                    showAppDialog(
                      context: context,
                      builder: (_) => ShowTruckDialog(truckId: widget.rowId),
                    );
                  } else if (displayData.isNotEmpty) {
                    Clipboard.setData(ClipboardData(text: displayData));
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text('Skopiowano: $displayData'),
                          duration: const Duration(seconds: 1),
                        ),
                      );
                  }
                },
                child: Container(
                  width: double.infinity,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: _buildInnerDisplay(scheme, displayData, isId, isNotes),
                ),
              ),
            ),
          ),
          if (_isHovered && !isId)
            Positioned(
              right: 2,
              child: Material(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.9),
                shape: const CircleBorder(),
                child: SizedBox(
                  height: 28,
                  width: 28,
                  child: IconButton(
                    tooltip: 'Edytuj',
                    padding: EdgeInsets.zero,
                    iconSize: 16,
                    icon: Icon(Icons.edit_outlined, color: scheme.onSurfaceVariant),
                    onPressed: widget.onEdit,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (tooltipColumns.contains(widget.columnName) && displayData.isNotEmpty) {
      return Tooltip(
        message: displayData,
        waitDuration: const Duration(milliseconds: 350),
        child: cellContent,
      );
    }

    return cellContent;
  }
}
