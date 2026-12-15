import '../models/truck.dart';
import 'price_calculator.dart';

/// Unit in which the user enters the average gross selling price for a product.
enum SellingPriceUnit {
  perKg,
  perOp;

  String get shortLabel => switch (this) {
        SellingPriceUnit.perKg => 'zł/kg',
        SellingPriceUnit.perOp => 'zł/op.',
      };

  String get storageKey => switch (this) {
        SellingPriceUnit.perKg => 'kg',
        SellingPriceUnit.perOp => 'op',
      };

  static SellingPriceUnit fromStorageKey(String? raw) {
    return raw == 'op' ? SellingPriceUnit.perOp : SellingPriceUnit.perKg;
  }
}

/// User-entered average gross selling price and unit for a single cargo line.
class GoodSellingInput {
  const GoodSellingInput({
    this.rawPrice = '',
    this.unit = SellingPriceUnit.perKg,
  });

  final String rawPrice;
  final SellingPriceUnit unit;
}

/// Profit breakdown for a single cargo item using simple gross difference
/// (`sellingPriceGross - landedCostGross`, without extra VAT/netto deduction).
class GoodProfitResult {
  const GoodProfitResult({
    required this.good,
    required this.unit,
    required this.kg,
    required this.packages,
    this.sellingPriceEntered,
    this.sellingPricePerKg,
    this.sellingPricePerOp,
    this.costPerKg,
    this.costPerOp,
    this.revenuePln,
    this.costPln,
    this.profitPln,
    this.profitPerKg,
    this.profitPerOp,
    this.marginPercent,
    this.missingDataReason,
  });

  final GoodItem good;
  final SellingPriceUnit unit;
  final double kg;
  final double packages;
  final double? sellingPriceEntered;
  final double? sellingPricePerKg;
  final double? sellingPricePerOp;
  final double? costPerKg;
  final double? costPerOp;
  final double? revenuePln;
  final double? costPln;
  final double? profitPln;
  final double? profitPerKg;
  final double? profitPerOp;
  final double? marginPercent;
  final String? missingDataReason;

  bool get hasPriceEntered =>
      sellingPriceEntered != null && sellingPriceEntered! > 0;

  bool get isCalculated => profitPln != null;

  bool get isProfitable => (profitPln ?? 0) >= 0;
}

/// Aggregated profit summary across an entire truck and each of its products.
class TruckProfitResult {
  const TruckProfitResult({
    required this.truck,
    required this.goods,
    required this.totalRevenuePln,
    required this.totalCostPln,
    required this.totalProfitPln,
    required this.calculatedKg,
    required this.calculatedCount,
    required this.totalGoodsCount,
    this.calculatedProfitPln = 0.0,
    this.korektaPln = 0.0,
    this.korektaNotatka = '',
    this.manualProfitPln,
    this.manualProfitNotatka = '',
    this.avgProfitPerKg,
    this.marginPercent,
  });

  final Truck truck;
  final List<GoodProfitResult> goods;
  final double totalRevenuePln;
  final double totalCostPln;
  final double totalProfitPln;
  final double calculatedProfitPln;
  final double calculatedKg;
  final int calculatedCount;
  final int totalGoodsCount;
  final double korektaPln;
  final String korektaNotatka;
  final double? manualProfitPln;
  final String manualProfitNotatka;
  final double? avgProfitPerKg;
  final double? marginPercent;

  bool get hasCalculatedGoods => calculatedCount > 0;

  bool get hasManualProfit => manualProfitPln != null;

  bool get hasAnyCalculated => calculatedCount > 0 || hasManualProfit;

  bool get hasCorrection => korektaPln > 0;

  bool get isComplete =>
      totalGoodsCount > 0 && calculatedCount == totalGoodsCount;

  bool get isProfitable => totalProfitPln >= 0;
}

/// Resolves a truck's saved whole-truck correction in PLN (`>= 0`).
double resolveTruckCorrectionPln(Truck truck) {
  final value = parseDecimalInput(truck.korekta);
  return value > 0 ? value : 0.0;
}

/// Resolves a truck's saved whole-truck manual profit override in PLN (signed).
///
/// Returns `null` when no manual profit is set; `0.0` and negative values are
/// valid explicit manual profit overrides.
double? resolveTruckManualProfitPln(Truck truck) {
  final cleaned = truck.zyskReczny
      .trim()
      .replaceAll(',', '.')
      .replaceAll(RegExp(r'\s+'), '');
  if (cleaned.isEmpty) return null;
  final parsed = double.tryParse(cleaned);
  if (parsed == null || !parsed.isFinite) return null;
  return parsed;
}

/// Stable local-storage key for a good's saved selling price entry.
String profitGoodStorageKey(Truck truck, GoodItem good, int index) {
  if (good.id != null) {
    return 'good_${good.id}';
  }
  final normalizedTruck = truck.id.trim();
  final normalizedGood = good.towar.trim().toLowerCase();
  return 'truck_${normalizedTruck}__${index}__$normalizedGood';
}

/// Resolves total weight in kg for a good, falling back to `iloscKgWOp * iloscOpakowan`.
double resolveGoodKg(GoodItem good) {
  final directKg = parseDecimalInput(good.iloscKg);
  if (directKg > 0) return directKg;
  final kgPerOp = parseDecimalInput(good.iloscKgWOp);
  final ops = parseDecimalInput(good.iloscOpakowan);
  if (kgPerOp > 0 && ops > 0) return kgPerOp * ops;
  return 0.0;
}

/// Resolves landed gross cost per kg (`cena_pl`), deriving from per-package cost when possible.
double? resolveGoodCostPerKg(GoodItem good, {double? kgOverride, double? packagesOverride}) {
  final direct = parseDecimalInput(good.cenaPl);
  if (direct > 0) return direct;
  final kg = kgOverride ?? resolveGoodKg(good);
  final packages = packagesOverride ?? parseDecimalInput(good.iloscOpakowan);
  final opCost = parseDecimalInput(good.cenaOpakowanie);
  if (opCost > 0 && packages > 0 && kg > 0) {
    return (opCost * packages) / kg;
  }
  return null;
}

/// Resolves landed gross cost per package (`cena_opakowanie`), deriving from per-kg cost when possible.
double? resolveGoodCostPerOp(GoodItem good, {double? kgOverride, double? packagesOverride}) {
  final direct = parseDecimalInput(good.cenaOpakowanie);
  if (direct > 0) return direct;
  final kg = kgOverride ?? resolveGoodKg(good);
  final packages = packagesOverride ?? parseDecimalInput(good.iloscOpakowan);
  final kgCost = parseDecimalInput(good.cenaPl);
  if (kgCost > 0 && kg > 0 && packages > 0) {
    return (kgCost * kg) / packages;
  }
  return null;
}

/// Returns true if a truck has at least one good with landed purchase cost and quantity ready.
bool isTruckReadyForProfit(Truck truck) {
  for (final good in truck.goods) {
    final kg = resolveGoodKg(good);
    final packages = parseDecimalInput(good.iloscOpakowan);
    final costPerKg = resolveGoodCostPerKg(good, kgOverride: kg, packagesOverride: packages);
    final costPerOp = resolveGoodCostPerOp(good, kgOverride: kg, packagesOverride: packages);
    if ((kg > 0 && costPerKg != null) || (packages > 0 && costPerOp != null)) {
      return true;
    }
  }
  return false;
}

/// Computes per-product and whole-truck profit from average gross selling prices.
///
/// Because `cena_pl` and `cena_opakowanie` already include 5% produce VAT,
/// profit is computed strictly as the gross difference:
/// - Per kg mode: `(sellingPricePerKg - costPerKg) * kg`
/// - Per package mode: `(sellingPricePerOp - costPerOp) * packages`
TruckProfitResult calculateTruckProfit({
  required Truck truck,
  required List<GoodSellingInput> inputs,
}) {
  final results = <GoodProfitResult>[];
  var totalRevenue = 0.0;
  var totalCost = 0.0;
  var calculatedKg = 0.0;
  var calculatedCount = 0;

  for (var i = 0; i < truck.goods.length; i++) {
    final good = truck.goods[i];
    final input = i < inputs.length ? inputs[i] : const GoodSellingInput();
    final kg = resolveGoodKg(good);
    final packages = parseDecimalInput(good.iloscOpakowan);
    final costPerKg = resolveGoodCostPerKg(
      good,
      kgOverride: kg,
      packagesOverride: packages,
    );
    final costPerOp = resolveGoodCostPerOp(
      good,
      kgOverride: kg,
      packagesOverride: packages,
    );

    final entered = parseDecimalInput(input.rawPrice);
    final hasPrice = entered > 0;

    if (input.unit == SellingPriceUnit.perKg) {
      String? missingReason;
      if (costPerKg == null && kg <= 0) {
        missingReason = 'Brak ceny zakupu (Cena PL) i wagi — kliknij „Rozlicz”.';
      } else if (costPerKg == null) {
        missingReason = 'Brak ceny zakupu (Cena PL) — kliknij „Rozlicz”.';
      } else if (kg <= 0) {
        missingReason = 'Brak wagi towaru w kg — kliknij „Rozlicz”.';
      }

      if (!hasPrice || missingReason != null) {
        results.add(
          GoodProfitResult(
            good: good,
            unit: input.unit,
            kg: kg,
            packages: packages,
            sellingPriceEntered: hasPrice ? entered : null,
            costPerKg: costPerKg,
            costPerOp: costPerOp,
            missingDataReason: missingReason,
          ),
        );
        continue;
      }

      final revenue = entered * kg;
      final cost = costPerKg! * kg;
      final profit = revenue - cost;
      final profitPerKg = entered - costPerKg;
      final profitPerOp = packages > 0 ? profit / packages : null;
      final equivSellPerOp = packages > 0 ? revenue / packages : null;
      final margin = revenue > 0 ? (profit / revenue) * 100.0 : null;

      totalRevenue += revenue;
      totalCost += cost;
      calculatedKg += kg;
      calculatedCount++;

      results.add(
        GoodProfitResult(
          good: good,
          unit: input.unit,
          kg: kg,
          packages: packages,
          sellingPriceEntered: entered,
          sellingPricePerKg: entered,
          sellingPricePerOp: equivSellPerOp,
          costPerKg: costPerKg,
          costPerOp: costPerOp,
          revenuePln: revenue,
          costPln: cost,
          profitPln: profit,
          profitPerKg: profitPerKg,
          profitPerOp: profitPerOp,
          marginPercent: margin,
        ),
      );
    } else {
      // SellingPriceUnit.perOp
      String? missingReason;
      if (packages <= 0) {
        missingReason =
            'Brak ilości opakowań — wpisz cenę w zł/kg lub uzupełnij w „Rozlicz”.';
      } else if (costPerOp == null) {
        missingReason = 'Brak ceny zakupu za opakowanie — kliknij „Rozlicz”.';
      }

      if (!hasPrice || missingReason != null) {
        results.add(
          GoodProfitResult(
            good: good,
            unit: input.unit,
            kg: kg,
            packages: packages,
            sellingPriceEntered: hasPrice ? entered : null,
            costPerKg: costPerKg,
            costPerOp: costPerOp,
            missingDataReason: missingReason,
          ),
        );
        continue;
      }

      final revenue = entered * packages;
      final cost = costPerOp! * packages;
      final profit = revenue - cost;
      final profitPerOp = entered - costPerOp;
      final profitPerKg = kg > 0 ? profit / kg : null;
      final equivSellPerKg = kg > 0 ? revenue / kg : null;
      final margin = revenue > 0 ? (profit / revenue) * 100.0 : null;

      totalRevenue += revenue;
      totalCost += cost;
      calculatedKg += kg;
      calculatedCount++;

      results.add(
        GoodProfitResult(
          good: good,
          unit: input.unit,
          kg: kg,
          packages: packages,
          sellingPriceEntered: entered,
          sellingPricePerKg: equivSellPerKg,
          sellingPricePerOp: entered,
          costPerKg: costPerKg,
          costPerOp: costPerOp,
          revenuePln: revenue,
          costPln: cost,
          profitPln: profit,
          profitPerKg: profitPerKg,
          profitPerOp: profitPerOp,
          marginPercent: margin,
        ),
      );
    }
  }

  final korektaPln = resolveTruckCorrectionPln(truck);
  final korektaNotatka = truck.korektaNotatka.trim();
  final calculatedProfit =
      calculatedCount > 0 ? (totalRevenue - totalCost) + korektaPln : 0.0;
  final manualProfit = resolveTruckManualProfitPln(truck);
  final manualNotatka = truck.zyskRecznyNotatka.trim();
  final totalProfit = manualProfit ?? calculatedProfit;
  final avgProfitPerKg = calculatedKg > 0 ? totalProfit / calculatedKg : null;
  final totalMargin =
      totalRevenue > 0 ? (totalProfit / totalRevenue) * 100.0 : null;

  return TruckProfitResult(
    truck: truck,
    goods: results,
    totalRevenuePln: totalRevenue,
    totalCostPln: totalCost,
    totalProfitPln: totalProfit,
    calculatedProfitPln: calculatedProfit,
    calculatedKg: calculatedKg,
    calculatedCount: calculatedCount,
    totalGoodsCount: truck.goods.length,
    korektaPln: korektaPln,
    korektaNotatka: korektaNotatka,
    manualProfitPln: manualProfit,
    manualProfitNotatka: manualNotatka,
    avgProfitPerKg: avgProfitPerKg,
    marginPercent: totalMargin,
  );
}
