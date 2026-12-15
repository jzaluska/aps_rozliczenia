import '../models/truck.dart';
import '../widgets/produce_icon.dart';
import 'profit_calculator.dart';

/// Sorting options available on the Profit Summary analysis page.
enum ProfitSummarySort {
  truckDesc('Nr auta (najnowsze)'),
  profitDesc('Zysk (od najwyższego)'),
  profitAsc('Zysk (od najniższego)'),
  marginDesc('Marża % (najwyższa)'),
  dateDesc('Miesiąc / data (najnowsze)'),
  dateAsc('Miesiąc / data (najstarsze)'),
  supplierAsc('Dostawca (A–Z)'),
  productAsc('Towar (A–Z)');

  const ProfitSummarySort(this.label);

  final String label;
}

/// Year-month bucket used for filtering and grouping profit entries.
class ProfitMonthKey implements Comparable<ProfitMonthKey> {
  const ProfitMonthKey(this.year, this.month);

  final int year;
  final int month;

  static const List<String> _polishMonths = [
    'Styczeń',
    'Luty',
    'Marzec',
    'Kwiecień',
    'Maj',
    'Czerwiec',
    'Lipiec',
    'Sierpień',
    'Wrzesień',
    'Październik',
    'Listopad',
    'Grudzień',
  ];

  String get monthName =>
      (month >= 1 && month <= 12) ? _polishMonths[month - 1] : '$month';

  String get label => '$monthName $year';

  String get storageKey => '$year-${month.toString().padLeft(2, '0')}';

  /// Descending chronological comparison (newest month first).
  @override
  int compareTo(ProfitMonthKey other) {
    final yearDiff = other.year.compareTo(year);
    if (yearDiff != 0) return yearDiff;
    return other.month.compareTo(month);
  }

  @override
  bool operator ==(Object other) =>
      other is ProfitMonthKey && other.year == year && other.month == month;

  @override
  int get hashCode => Object.hash(year, month);
}

/// Filter choice metadata (used for suppliers and products).
class ProfitFilterOption {
  const ProfitFilterOption({
    required this.key,
    required this.label,
    required this.count,
  });

  final String key;
  final String label;
  final int count;
}

/// Filtered, profit-only view of a single truck and its matching calculated goods.
class ProfitSummaryTruckEntry {
  ProfitSummaryTruckEntry({
    required this.truck,
    required this.date,
    required this.monthKey,
    required this.supplierKey,
    required this.supplierLabel,
    required this.goods,
    required this.totalCalculatedGoodsOnTruck,
    required this.totalRevenuePln,
    required this.totalCostPln,
    required this.totalProfitPln,
    required this.marginPercent,
    this.korektaPln = 0.0,
    this.korektaNotatka = '',
    this.manualProfitPln,
    this.manualProfitNotatka = '',
    this.calculatedProfitPln,
  }) : primaryProductSortKey = _computePrimaryProductSortKey(goods);

  final Truck truck;
  final DateTime? date;
  final ProfitMonthKey? monthKey;
  final String supplierKey;
  final String supplierLabel;
  final List<GoodProfitResult> goods;
  final int totalCalculatedGoodsOnTruck;
  final double totalRevenuePln;
  final double totalCostPln;
  final double totalProfitPln;
  final double? marginPercent;
  final double korektaPln;
  final String korektaNotatka;
  final double? manualProfitPln;
  final String manualProfitNotatka;
  final double? calculatedProfitPln;
  final String primaryProductSortKey;

  bool get isProfitable => totalProfitPln >= 0;

  bool get hasCorrection => korektaPln > 0;

  bool get hasManualProfit => manualProfitPln != null;

  bool get isFilteredSubset => goods.length < totalCalculatedGoodsOnTruck;

  static String _computePrimaryProductSortKey(List<GoodProfitResult> goods) {
    if (goods.isEmpty) return '';
    var best = resolveCanonicalProductGroup(goods.first.good.towar).key;
    for (var i = 1; i < goods.length; i++) {
      final candidate = resolveCanonicalProductGroup(goods[i].good.towar).key;
      if (candidate.compareTo(best) < 0) {
        best = candidate;
      }
    }
    return best;
  }
}

/// Aggregated profit metrics grouped by supplier, product, or month.
class ProfitGroupAggregate {
  const ProfitGroupAggregate({
    required this.key,
    required this.label,
    required this.truckCount,
    required this.itemCount,
    required this.revenuePln,
    required this.costPln,
    required this.profitPln,
    required this.marginPercent,
    required this.avgProfitPerTruck,
    required this.profitableCount,
    required this.lossCount,
    this.korektaPln = 0.0,
    this.monthKey,
  });

  final String key;
  final String label;
  final int truckCount;
  final int itemCount;
  final double revenuePln;
  final double costPln;
  final double profitPln;
  final double? marginPercent;
  final double avgProfitPerTruck;
  final int profitableCount;
  final int lossCount;
  final double korektaPln;
  final ProfitMonthKey? monthKey;

  bool get isProfitable => profitPln >= 0;

  bool get hasCorrection => korektaPln > 0;
}

/// Complete analytical report produced from the active month/supplier/product filters.
class ProfitSummaryReport {
  const ProfitSummaryReport({
    required this.entries,
    required this.availableMonths,
    required this.availableSuppliers,
    required this.availableProducts,
    required this.totalRevenuePln,
    required this.totalCostPln,
    required this.totalProfitPln,
    required this.marginPercent,
    required this.truckCount,
    required this.itemCount,
    required this.profitableTruckCount,
    required this.lossTruckCount,
    required this.avgProfitPerTruck,
    required this.bySupplier,
    required this.byProduct,
    required this.byMonth,
    required this.totalTrucksWithCalculatedProfit,
    this.totalKorektaPln = 0.0,
  });

  final List<ProfitSummaryTruckEntry> entries;
  final List<ProfitMonthKey> availableMonths;
  final List<ProfitFilterOption> availableSuppliers;
  final List<ProfitFilterOption> availableProducts;
  final double totalRevenuePln;
  final double totalCostPln;
  final double totalProfitPln;
  final double? marginPercent;
  final int truckCount;
  final int itemCount;
  final int profitableTruckCount;
  final int lossTruckCount;
  final double avgProfitPerTruck;
  final List<ProfitGroupAggregate> bySupplier;
  final List<ProfitGroupAggregate> byProduct;
  final List<ProfitGroupAggregate> byMonth;
  final int totalTrucksWithCalculatedProfit;
  final double totalKorektaPln;

  bool get isProfitable => totalProfitPln >= 0;

  bool get hasCorrection => totalKorektaPln > 0;
}

final RegExp _profitWhitespaceRegex = RegExp(r'\s+');

/// Resolves the analytical date for a truck (unloading date first, loading date fallback).
DateTime? resolveTruckProfitDate(Truck truck) =>
    truck.dataRozladunku ?? truck.dataZaladunku;

/// Canonical case-insensitive filter key for supplier and product names.
String normalizeProfitFilterKey(String raw) {
  final collapsed = raw.trim().replaceAll(_profitWhitespaceRegex, ' ');
  return collapsed.toLowerCase();
}

/// Formats a display label for a supplier or product name.
String formatProfitFilterLabel(String raw, {required String fallback}) {
  final collapsed = raw.trim().replaceAll(_profitWhitespaceRegex, ' ');
  if (collapsed.isEmpty) return fallback;
  return collapsed[0].toUpperCase() + collapsed.substring(1);
}

/// Calculates truck profit directly from saved MySQL selling prices on each [GoodItem].
TruckProfitResult calculateTruckProfitFromSaved(Truck truck) {
  final inputs = [
    for (final good in truck.goods)
      GoodSellingInput(
        rawPrice: good.cenaSprzedazy,
        unit: SellingPriceUnit.fromStorageKey(good.cenaSprzedazyJednostka),
      ),
  ];
  return calculateTruckProfit(truck: truck, inputs: inputs);
}

/// Builds a filtered, sorted, and aggregated profit report.
///
/// Only goods with a calculated profit (landed purchase cost + saved gross selling price)
/// are included. When filtering by product (e.g. "Pomidor"), each truck's totals and the
/// overall KPIs reflect strictly the matching product lines.
ProfitSummaryReport buildProfitSummaryReport({
  required List<Truck> trucks,
  Set<ProfitMonthKey> selectedMonths = const {},
  Set<String> selectedSupplierKeys = const {},
  Set<String> selectedProductKeys = const {},
  ProfitSummarySort sort = ProfitSummarySort.truckDesc,
}) {
  final monthSet = <ProfitMonthKey>{};
  final supplierLabels = <String, String>{};
  final supplierTruckCounts = <String, int>{};
  final productLabels = <String, String>{};
  final productItemCounts = <String, int>{};

  final entries = <ProfitSummaryTruckEntry>[];
  var totalTrucksWithProfit = 0;

  for (final truck in trucks) {
    if (truck.anulowane) continue;
    final fullProfit = calculateTruckProfitFromSaved(truck);
    final calculatedGoods =
        fullProfit.goods.where((g) => g.isCalculated).toList();
    if (calculatedGoods.isEmpty && !fullProfit.hasManualProfit) continue;

    totalTrucksWithProfit++;

    final date = resolveTruckProfitDate(truck)?.toLocal();
    final monthKey =
        date != null ? ProfitMonthKey(date.year, date.month) : null;
    if (monthKey != null) {
      monthSet.add(monthKey);
    }

    final supplierLabel =
        formatProfitFilterLabel(truck.dostawca, fallback: 'Brak dostawcy');
    final supplierKey = normalizeProfitFilterKey(supplierLabel);
    supplierLabels.putIfAbsent(supplierKey, () => supplierLabel);
    supplierTruckCounts[supplierKey] =
        (supplierTruckCounts[supplierKey] ?? 0) + 1;

    for (final g in calculatedGoods) {
      final prodGroup =
          resolveCanonicalProductGroup(g.good.towar, fallback: 'Inny towar');
      productLabels.putIfAbsent(prodGroup.key, () => prodGroup.label);
      productItemCounts[prodGroup.key] =
          (productItemCounts[prodGroup.key] ?? 0) + 1;
    }

    // Apply independent Month filter.
    if (selectedMonths.isNotEmpty) {
      if (monthKey == null || !selectedMonths.contains(monthKey)) continue;
    }

    // Apply independent Supplier filter.
    if (selectedSupplierKeys.isNotEmpty &&
        !selectedSupplierKeys.contains(supplierKey)) {
      continue;
    }

    // Apply independent Product filter to individual good lines.
    final matchedGoods = selectedProductKeys.isEmpty
        ? calculatedGoods
        : calculatedGoods.where((g) {
            final prodGroup = resolveCanonicalProductGroup(
              g.good.towar,
              fallback: 'Inny towar',
            );
            return selectedProductKeys.contains(prodGroup.key);
          }).toList();

    final hasManualOverride =
        selectedProductKeys.isEmpty && fullProfit.hasManualProfit;
    if (matchedGoods.isEmpty && !hasManualOverride) continue;

    var truckRevenue = 0.0;
    var truckCost = 0.0;
    for (final g in matchedGoods) {
      truckRevenue += g.revenuePln ?? 0.0;
      truckCost += g.costPln ?? 0.0;
    }
    // Corrections and manual profit overrides belong strictly to the whole truck
    // (never individual products), so apply them when no product subset filter is active.
    final rawKorekta =
        selectedProductKeys.isEmpty ? resolveTruckCorrectionPln(truck) : 0.0;
    final truckKorekta = hasManualOverride ? 0.0 : rawKorekta;
    final truckKorektaNotatka =
        (!hasManualOverride && selectedProductKeys.isEmpty)
            ? truck.korektaNotatka.trim()
            : '';
    final calculatedProfit = matchedGoods.isNotEmpty
        ? (truckRevenue - truckCost) + rawKorekta
        : null;
    final truckProfit = hasManualOverride
        ? fullProfit.manualProfitPln!
        : (truckRevenue - truckCost) + truckKorekta;
    final truckMargin =
        truckRevenue > 0 ? (truckProfit / truckRevenue) * 100.0 : null;

    entries.add(
      ProfitSummaryTruckEntry(
        truck: truck,
        date: date,
        monthKey: monthKey,
        supplierKey: supplierKey,
        supplierLabel: supplierLabel,
        goods: matchedGoods,
        totalCalculatedGoodsOnTruck: calculatedGoods.length,
        totalRevenuePln: truckRevenue,
        totalCostPln: truckCost,
        totalProfitPln: truckProfit,
        marginPercent: truckMargin,
        korektaPln: truckKorekta,
        korektaNotatka: truckKorektaNotatka,
        manualProfitPln: hasManualOverride ? fullProfit.manualProfitPln : null,
        manualProfitNotatka:
            hasManualOverride ? fullProfit.manualProfitNotatka : '',
        calculatedProfitPln: hasManualOverride ? calculatedProfit : null,
      ),
    );
  }

  // Sort entries according to the selected criterion.
  entries.sort((a, b) => _compareEntries(a, b, sort));

  // Compute overall KPIs across filtered entries.
  var totalRevenue = 0.0;
  var totalCost = 0.0;
  var totalProfit = 0.0;
  var totalKorekta = 0.0;
  var totalItems = 0;
  var profitableTrucks = 0;
  var lossTrucks = 0;

  for (final e in entries) {
    totalRevenue += e.totalRevenuePln;
    totalCost += e.totalCostPln;
    totalProfit += e.totalProfitPln;
    totalKorekta += e.korektaPln;
    totalItems += e.goods.length;
    if (e.isProfitable) {
      profitableTrucks++;
    } else {
      lossTrucks++;
    }
  }
  final totalMargin =
      totalRevenue > 0 ? (totalProfit / totalRevenue) * 100.0 : null;
  final avgProfitPerTruck =
      entries.isNotEmpty ? totalProfit / entries.length : 0.0;

  // Build grouped aggregations on the filtered dataset.
  final bySupplier = _aggregateBySupplier(entries);
  final byProduct = _aggregateByProduct(entries);
  final byMonth = _aggregateByMonth(entries);

  final availableMonths = monthSet.toList()..sort();
  final availableSuppliers = supplierLabels.entries
      .map(
        (e) => ProfitFilterOption(
          key: e.key,
          label: e.value,
          count: supplierTruckCounts[e.key] ?? 0,
        ),
      )
      .toList()
    ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));

  final availableProducts = productLabels.entries
      .map(
        (e) => ProfitFilterOption(
          key: e.key,
          label: e.value,
          count: productItemCounts[e.key] ?? 0,
        ),
      )
      .toList()
    ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));

  return ProfitSummaryReport(
    entries: entries,
    availableMonths: availableMonths,
    availableSuppliers: availableSuppliers,
    availableProducts: availableProducts,
    totalRevenuePln: totalRevenue,
    totalCostPln: totalCost,
    totalProfitPln: totalProfit,
    marginPercent: totalMargin,
    truckCount: entries.length,
    itemCount: totalItems,
    profitableTruckCount: profitableTrucks,
    lossTruckCount: lossTrucks,
    avgProfitPerTruck: avgProfitPerTruck,
    bySupplier: bySupplier,
    byProduct: byProduct,
    byMonth: byMonth,
    totalTrucksWithCalculatedProfit: totalTrucksWithProfit,
    totalKorektaPln: totalKorekta,
  );
}

int _compareEntries(
  ProfitSummaryTruckEntry a,
  ProfitSummaryTruckEntry b,
  ProfitSummarySort sort,
) {
  int cmp;
  switch (sort) {
    case ProfitSummarySort.truckDesc:
      return compareTruckIdsDesc(a.truck.id, b.truck.id);
    case ProfitSummarySort.profitDesc:
      cmp = b.totalProfitPln.compareTo(a.totalProfitPln);
    case ProfitSummarySort.profitAsc:
      cmp = a.totalProfitPln.compareTo(b.totalProfitPln);
    case ProfitSummarySort.marginDesc:
      final ma = a.marginPercent ?? double.negativeInfinity;
      final mb = b.marginPercent ?? double.negativeInfinity;
      cmp = mb.compareTo(ma);
    case ProfitSummarySort.dateDesc:
      cmp = _compareNullableDateDesc(a.date, b.date);
    case ProfitSummarySort.dateAsc:
      cmp = _compareNullableDateAsc(a.date, b.date);
    case ProfitSummarySort.supplierAsc:
      cmp = a.supplierKey.compareTo(b.supplierKey);
    case ProfitSummarySort.productAsc:
      cmp = a.primaryProductSortKey.compareTo(b.primaryProductSortKey);
  }
  if (cmp != 0) return cmp;
  return compareTruckIdsDesc(a.truck.id, b.truck.id);
}

int _compareNullableDateDesc(DateTime? a, DateTime? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return b.compareTo(a);
}

int _compareNullableDateAsc(DateTime? a, DateTime? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return a.compareTo(b);
}

List<ProfitGroupAggregate> _aggregateBySupplier(
  List<ProfitSummaryTruckEntry> entries,
) {
  final buckets = <String, _GroupAcc>{};
  for (final e in entries) {
    final acc =
        buckets.putIfAbsent(e.supplierKey, () => _GroupAcc(e.supplierLabel));
    acc.addTruck(
      truckId: e.truck.id,
      revenue: e.totalRevenuePln,
      cost: e.totalCostPln,
      profit: e.totalProfitPln,
      korekta: e.korektaPln,
      itemCount: e.goods.length,
    );
  }
  final list = buckets.entries.map((e) => e.value.toAggregate(e.key)).toList()
    ..sort((a, b) => b.profitPln.compareTo(a.profitPln));
  return list;
}

List<ProfitGroupAggregate> _aggregateByProduct(
  List<ProfitSummaryTruckEntry> entries,
) {
  final buckets = <String, _GroupAcc>{};
  for (final e in entries) {
    for (final g in e.goods) {
      final prodGroup =
          resolveCanonicalProductGroup(g.good.towar, fallback: 'Inny towar');
      final acc =
          buckets.putIfAbsent(prodGroup.key, () => _GroupAcc(prodGroup.label));
      acc.addItem(
        truckId: e.truck.id,
        revenue: g.revenuePln ?? 0.0,
        cost: g.costPln ?? 0.0,
      );
    }
  }
  final list = buckets.entries.map((e) => e.value.toAggregate(e.key)).toList()
    ..sort((a, b) => b.profitPln.compareTo(a.profitPln));
  return list;
}

List<ProfitGroupAggregate> _aggregateByMonth(
  List<ProfitSummaryTruckEntry> entries,
) {
  final buckets = <String, _GroupAcc>{};
  for (final e in entries) {
    final key = e.monthKey?.storageKey ?? 'no_date';
    final label = e.monthKey?.label ?? 'Brak daty';
    final acc = buckets.putIfAbsent(
      key,
      () => _GroupAcc(label, monthKey: e.monthKey),
    );
    acc.addTruck(
      truckId: e.truck.id,
      revenue: e.totalRevenuePln,
      cost: e.totalCostPln,
      profit: e.totalProfitPln,
      korekta: e.korektaPln,
      itemCount: e.goods.length,
    );
  }
  final list = buckets.entries.map((e) => e.value.toAggregate(e.key)).toList()
    ..sort((a, b) {
      if (a.monthKey == null && b.monthKey == null) return 0;
      if (a.monthKey == null) return 1;
      if (b.monthKey == null) return -1;
      return a.monthKey!.compareTo(b.monthKey!);
    });
  return list;
}

class _GroupAcc {
  _GroupAcc(this.label, {this.monthKey});

  final String label;
  final ProfitMonthKey? monthKey;
  final Set<String> _truckIds = {};
  double _revenue = 0.0;
  double _cost = 0.0;
  double _profit = 0.0;
  double _korekta = 0.0;
  int _items = 0;
  int _profitable = 0;
  int _loss = 0;

  void addTruck({
    required String truckId,
    required double revenue,
    required double cost,
    required double profit,
    double korekta = 0.0,
    required int itemCount,
  }) {
    _truckIds.add(truckId);
    _revenue += revenue;
    _cost += cost;
    _profit += profit;
    _korekta += korekta;
    _items += itemCount;
    if (profit >= 0) {
      _profitable++;
    } else {
      _loss++;
    }
  }

  void addItem({
    required String truckId,
    required double revenue,
    required double cost,
  }) {
    final itemProfit = revenue - cost;
    _truckIds.add(truckId);
    _revenue += revenue;
    _cost += cost;
    _profit += itemProfit;
    _items++;
    if (itemProfit >= 0) {
      _profitable++;
    } else {
      _loss++;
    }
  }

  ProfitGroupAggregate toAggregate(String key) {
    final profit = _profit;
    final margin = _revenue > 0 ? (profit / _revenue) * 100.0 : null;
    final trucksCount = _truckIds.length;
    return ProfitGroupAggregate(
      key: key,
      label: label,
      truckCount: trucksCount,
      itemCount: _items,
      revenuePln: _revenue,
      costPln: _cost,
      profitPln: profit,
      marginPercent: margin,
      avgProfitPerTruck: trucksCount > 0 ? profit / trucksCount : 0.0,
      profitableCount: _profitable,
      lossCount: _loss,
      korektaPln: _korekta,
      monthKey: monthKey,
    );
  }
}
