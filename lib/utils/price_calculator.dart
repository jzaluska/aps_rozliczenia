import '../models/truck.dart';

/// Multiplier for 23% VAT applied strictly to transport when transport VAT is enabled.
const double kTransportVatMultiplier = 1.23;

/// Multiplier for 5% VAT applied to fruits & vegetables after adding logistics costs.
const double kProduceVatMultiplier = 1.05;

/// Currency of the purchase price entered for a cargo line.
enum SettlementPriceCurrency { eur, pln }

/// Unit of the purchase price entered for a cargo line.
enum SettlementPriceUnit { perKg, perOp }

/// Input values for a single cargo line inside a whole-truck settlement.
class GoodSettlementInput {
  const GoodSettlementInput({
    required this.towar,
    required this.iloscPalet,
    required this.iloscKg,
    required this.iloscOpakowan,
    required this.cenaEur,
    this.currency = SettlementPriceCurrency.eur,
    this.unit = SettlementPriceUnit.perKg,
  });

  final String towar;
  final double iloscPalet;
  final double iloscKg;
  final double iloscOpakowan;

  /// Purchase price value in the selected [currency] and [unit]
  /// (historically named `cenaEur` when only EUR/kg was supported).
  final double cenaEur;
  final SettlementPriceCurrency currency;
  final SettlementPriceUnit unit;
}

/// Calculated landed cost breakdown for a single cargo line.
class GoodSettlementResult {
  const GoodSettlementResult({
    this.cenaPlPerKg,
    this.cenaPlPerOp,
    this.kgPerOp,
    this.opPerPal,
    this.paletteShare,
    this.sharedCostPln,
    this.sharedCostPerKgPln,
    this.purchasePerKgPln,
    this.subtotalPerKgPln,
    this.warning,
  });

  final double? cenaPlPerKg;
  final double? cenaPlPerOp;
  final double? kgPerOp;
  final double? opPerPal;
  final double? paletteShare;
  final double? sharedCostPln;
  final double? sharedCostPerKgPln;
  final double? purchasePerKgPln;
  final double? subtotalPerKgPln;
  final String? warning;

  bool get isValid => warning == null && cenaPlPerKg != null;
}

/// Calculated landed cost breakdown for an entire truck and all its goods.
class TruckSettlementResult {
  const TruckSettlementResult({
    required this.totalPalettes,
    required this.transportPln,
    required this.agencyPln,
    required this.totalSharedCostsPln,
    this.costPerPalettePln,
    required this.goods,
    this.globalWarning,
  });

  final double totalPalettes;
  final double transportPln;
  final double agencyPln;
  final double totalSharedCostsPln;
  final double? costPerPalettePln;
  final List<GoodSettlementResult> goods;
  final String? globalWarning;

  bool get isValid =>
      globalWarning == null &&
      goods.isNotEmpty &&
      goods.every((g) => g.isValid);
}

double _round6(double value) => double.parse(value.toStringAsFixed(6));

/// Parses decimal input supporting both Polish comma and dot separators.
double parseDecimalInput(String raw) {
  final cleaned = raw.trim().replaceAll(',', '.');
  if (cleaned.isEmpty) return 0.0;
  return double.tryParse(cleaned) ?? 0.0;
}

/// Calculates landed PLN prices for every cargo item on a truck.
///
/// Formula:
/// - Transport in PLN: `transportEur * kursEur * (vatTransport ? 1.23 : 1.0)`
/// - Customs agency in PLN: `kosztAgencjiPln` (always entered gross, no extra VAT)
/// - Shared costs (`transportPln + agencyPln`) are split across goods proportionally
///   to each item's palette share (`iloscPalet / totalPalettes`).
/// - Purchase cost per item depends on `currency` (`€` converted by `kursEur`, or `zł`)
///   and `unit` (`perKg` or `perOp` using `iloscOpakowan`).
/// - When [includeProduceVat] is `true`, 5% produce VAT (`* 1.05`) is applied to
///   the subtotal; when `false` (gross supplier prices), multiplier is `1.0`.
/// - Landed price per packaging (when `iloscOpakowan > 0`):
///   `exactTotalCost / iloscOpakowan`.
TruckSettlementResult calculateTruckSettlement({
  required double transportEur,
  required double kosztAgencjiPln,
  required double kursEur,
  required bool vatTransport,
  bool includeProduceVat = true,
  required List<GoodSettlementInput> goods,
}) {
  final safeTransportEur = transportEur > 0 ? transportEur : 0.0;
  final safeAgencyPln = kosztAgencjiPln > 0 ? kosztAgencjiPln : 0.0;
  final totalPalettes = goods.fold<double>(
    0.0,
    (sum, item) => sum + (item.iloscPalet > 0 ? item.iloscPalet : 0.0),
  );
  final needsEurRate = safeTransportEur > 0 ||
      goods.any((g) => g.currency == SettlementPriceCurrency.eur);

  final transportPln = kursEur > 0
      ? safeTransportEur *
          kursEur *
          (vatTransport ? kTransportVatMultiplier : 1.0)
      : 0.0;
  final totalSharedCostsPln = transportPln + safeAgencyPln;
  final costPerPalettePln =
      totalPalettes > 0 ? totalSharedCostsPln / totalPalettes : null;

  if (goods.isEmpty) {
    return TruckSettlementResult(
      totalPalettes: 0,
      transportPln: transportPln,
      agencyPln: safeAgencyPln,
      totalSharedCostsPln: totalSharedCostsPln,
      costPerPalettePln: null,
      goods: const [],
      globalWarning: 'To auto nie ma żadnych towarów do rozliczenia.',
    );
  }

  if (needsEurRate && kursEur <= 0) {
    return TruckSettlementResult(
      totalPalettes: totalPalettes,
      transportPln: 0,
      agencyPln: safeAgencyPln,
      totalSharedCostsPln: safeAgencyPln,
      costPerPalettePln: null,
      goods: List<GoodSettlementResult>.filled(
        goods.length,
        const GoodSettlementResult(),
      ),
      globalWarning: 'Podaj poprawny kurs EUR większy od 0.',
    );
  }

  if (totalPalettes <= 0) {
    return TruckSettlementResult(
      totalPalettes: 0,
      transportPln: transportPln,
      agencyPln: safeAgencyPln,
      totalSharedCostsPln: totalSharedCostsPln,
      costPerPalettePln: null,
      goods: List<GoodSettlementResult>.filled(
        goods.length,
        const GoodSettlementResult(warning: 'Podaj liczbę palet (> 0).'),
      ),
      globalWarning: 'Łączna liczba palet w aucie musi być większa od 0.',
    );
  }

  final vatMultiplier = includeProduceVat ? kProduceVatMultiplier : 1.0;
  final itemResults = <GoodSettlementResult>[];
  for (final item in goods) {
    final kgPerOp = (item.iloscKg > 0 && item.iloscOpakowan > 0)
        ? item.iloscKg / item.iloscOpakowan
        : null;
    final opPerPal = (item.iloscPalet > 0 && item.iloscOpakowan > 0)
        ? item.iloscOpakowan / item.iloscPalet
        : null;

    if (item.iloscPalet <= 0) {
      itemResults.add(
        GoodSettlementResult(
          kgPerOp: kgPerOp,
          warning: 'Podaj ilość palet (> 0).',
        ),
      );
      continue;
    }

    final paletteShare = item.iloscPalet / totalPalettes;
    final sharedCostPln = totalSharedCostsPln * paletteShare;

    if (item.iloscKg <= 0) {
      itemResults.add(
        GoodSettlementResult(
          opPerPal: opPerPal,
          paletteShare: paletteShare,
          sharedCostPln: sharedCostPln,
          warning: 'Podaj łączną wagę towaru w kg (> 0).',
        ),
      );
      continue;
    }

    if (item.unit == SettlementPriceUnit.perOp && item.iloscOpakowan <= 0) {
      itemResults.add(
        GoodSettlementResult(
          kgPerOp: kgPerOp,
          opPerPal: opPerPal,
          paletteShare: paletteShare,
          sharedCostPln: sharedCostPln,
          sharedCostPerKgPln: sharedCostPln / item.iloscKg,
          warning: 'Podaj ilość opakowań (> 0) dla ceny za op.',
        ),
      );
      continue;
    }

    if (item.cenaEur <= 0) {
      final currencyLabel =
          item.currency == SettlementPriceCurrency.eur ? 'EUR' : 'PLN';
      final unitLabel =
          item.unit == SettlementPriceUnit.perKg ? 'kg' : 'op.';
      itemResults.add(
        GoodSettlementResult(
          kgPerOp: kgPerOp,
          opPerPal: opPerPal,
          paletteShare: paletteShare,
          sharedCostPln: sharedCostPln,
          sharedCostPerKgPln: sharedCostPln / item.iloscKg,
          warning: 'Podaj cenę zakupu w $currencyLabel/$unitLabel (> 0).',
        ),
      );
      continue;
    }

    final sharedCostPerKgPln = sharedCostPln / item.iloscKg;
    final unitPricePln = item.currency == SettlementPriceCurrency.eur
        ? item.cenaEur * kursEur
        : item.cenaEur;
    final double purchasePerKgPln;
    final double purchaseTotalPln;
    if (item.unit == SettlementPriceUnit.perOp) {
      purchaseTotalPln = unitPricePln * item.iloscOpakowan;
      purchasePerKgPln = purchaseTotalPln / item.iloscKg;
    } else {
      purchasePerKgPln = unitPricePln;
      purchaseTotalPln = unitPricePln * item.iloscKg;
    }

    final subtotalPerKgPln = purchasePerKgPln + sharedCostPerKgPln;
    final exactPerKg = subtotalPerKgPln * vatMultiplier;

    if (!exactPerKg.isFinite) {
      itemResults.add(
        const GoodSettlementResult(
          warning: 'Nie udało się obliczyć ceny — sprawdź wpisane dane.',
        ),
      );
      continue;
    }

    final exactTotalPln = (purchaseTotalPln + sharedCostPln) * vatMultiplier;
    final cenaPlPerOp = item.iloscOpakowan > 0
        ? _round6(exactTotalPln / item.iloscOpakowan)
        : null;

    itemResults.add(
      GoodSettlementResult(
        cenaPlPerKg: _round6(exactPerKg),
        cenaPlPerOp: cenaPlPerOp,
        kgPerOp: kgPerOp,
        opPerPal: opPerPal,
        paletteShare: paletteShare,
        sharedCostPln: sharedCostPln,
        sharedCostPerKgPln: sharedCostPerKgPln,
        purchasePerKgPln: purchasePerKgPln,
        subtotalPerKgPln: subtotalPerKgPln,
      ),
    );
  }

  return TruckSettlementResult(
    totalPalettes: totalPalettes,
    transportPln: transportPln,
    agencyPln: safeAgencyPln,
    totalSharedCostsPln: totalSharedCostsPln,
    costPerPalettePln: costPerPalettePln,
    goods: itemResults,
  );
}

/// Resolves the initial EUR exchange rate for a truck settlement dialog:
/// 1. The truck's own saved `kursEur` (if > 0)
/// 2. The last EUR rate saved during this session ([lastUsedEurRate])
/// 3. The previous truck's valid `kursEur` from [allTrucks] (sorted newest-first).
({String rate, bool isSuggested}) resolveInitialEurRate({
  required Truck truck,
  required List<Truck> allTrucks,
  String? lastUsedEurRate,
}) {
  if (parseDecimalInput(truck.kursEur) > 0) {
    return (rate: truck.kursEur.trim(), isSuggested: false);
  }
  if (lastUsedEurRate != null && parseDecimalInput(lastUsedEurRate) > 0) {
    return (rate: lastUsedEurRate.trim(), isSuggested: true);
  }

  // Prefer the closest preceding truck in descending ID order, then fall back to any valid rate.
  final currentIdx = allTrucks.indexWhere((t) => t.id == truck.id);
  if (currentIdx >= 0) {
    for (var i = currentIdx + 1; i < allTrucks.length; i++) {
      if (parseDecimalInput(allTrucks[i].kursEur) > 0) {
        return (rate: allTrucks[i].kursEur.trim(), isSuggested: true);
      }
    }
  }
  for (final other in allTrucks) {
    if (other.id == truck.id) continue;
    if (parseDecimalInput(other.kursEur) > 0) {
      return (rate: other.kursEur.trim(), isSuggested: true);
    }
  }
  return (rate: '', isSuggested: false);
}
