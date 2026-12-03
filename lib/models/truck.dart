import 'package:material_ui/material_ui.dart';

/// Semantic delivery & customs status of a truck, used for dashboard counters,
/// calendar color-coding, and table filtering.
enum TruckStatus {
  /// Both SAD and ZC 299/291 customs documents are completed.
  completed,

  /// In transit, but base shipping documents (`dok`) have not been sent yet.
  missingDocs,

  /// In transit with `dok` ready, but transport invoice (`fv_za_transport`) is missing.
  missingTransportInvoice,

  /// In transit with both `dok` and transport invoice present.
  readyInTransit,
}

/// Represents a single cargo item row from the `goods` table.
class GoodItem {
  const GoodItem({
    this.id,
    required this.truckId,
    required this.towar,
    this.cena = '',
    this.iloscPalet = '',
    this.iloscKgWOp = '',
    this.iloscOpakowan = '',
    this.iloscKg = '',
    this.cenaOpakowanie = '',
    this.cenaPl = '',
  });

  final int? id;
  final String truckId;
  final String towar;
  final String cena;
  final String iloscPalet;
  final String iloscKgWOp;
  final String iloscOpakowan;
  final String iloscKg;
  final String cenaOpakowanie;
  final String cenaPl;

  factory GoodItem.fromRow(Map<String, dynamic> row, String truckId) {
    return GoodItem(
      id: parseNullableInt(row['good_id'] ?? row['id']),
      truckId: truckId,
      towar: row['towar']?.toString() ?? '',
      cena: row['cena']?.toString() ?? '',
      iloscPalet: row['ilosc_palet']?.toString() ?? '',
      iloscKgWOp: row['ilosc_kg_w_op']?.toString() ?? '',
      iloscOpakowan: row['ilosc_opakowan']?.toString() ?? '',
      iloscKg: row['ilosc_kg']?.toString() ?? '',
      cenaOpakowanie: row['cena_opakowanie']?.toString() ?? '',
      cenaPl: row['cena_pl']?.toString() ?? '',
    );
  }

  /// Returns the cell value matching a SQL column name in `goods`.
  String valueForColumn(String columnName) {
    return switch (columnName) {
      'towar' => towar,
      'cena' => cena,
      'ilosc_palet' => iloscPalet,
      'ilosc_kg_w_op' => iloscKgWOp,
      'ilosc_opakowan' => iloscOpakowan,
      'ilosc_kg' => iloscKg,
      'cena_opakowanie' => cenaOpakowanie,
      'cena_pl' => cenaPl,
      _ => '',
    };
  }

  GoodItem copyWith({
    int? id,
    String? truckId,
    String? towar,
    String? cena,
    String? iloscPalet,
    String? iloscKgWOp,
    String? iloscOpakowan,
    String? iloscKg,
    String? cenaOpakowanie,
    String? cenaPl,
  }) {
    return GoodItem(
      id: id ?? this.id,
      truckId: truckId ?? this.truckId,
      towar: towar ?? this.towar,
      cena: cena ?? this.cena,
      iloscPalet: iloscPalet ?? this.iloscPalet,
      iloscKgWOp: iloscKgWOp ?? this.iloscKgWOp,
      iloscOpakowan: iloscOpakowan ?? this.iloscOpakowan,
      iloscKg: iloscKg ?? this.iloscKg,
      cenaOpakowanie: cenaOpakowanie ?? this.cenaOpakowanie,
      cenaPl: cenaPl ?? this.cenaPl,
    );
  }
}

/// Represents a transport record from `trucks` joined with its `goods`.
class Truck {
  const Truck({
    required this.id,
    this.dataZaladunku,
    this.dataRozladunku,
    this.dok = false,
    this.sad = false,
    this.zc299291 = false,
    this.czyKg = false,
    this.czyWnt = false,
    this.dostawca = '',
    this.stawkaZaFrachtEuro = '',
    this.kosztAgencji = '',
    this.nrRejAuta = '',
    this.uwagi = '',
    this.firmaTransportowa = '',
    this.fvZaTransport = '',
    this.agencjaCelna = '',
    this.fvOdAgencji = '',
    this.iloscKgAuto = '',
    this.kursEur = '',
    this.goods = const [],
  });

  final String id;
  final DateTime? dataZaladunku;
  final DateTime? dataRozladunku;
  final bool dok;
  final bool sad;
  final bool zc299291;
  final bool czyKg;
  final bool czyWnt;
  final String dostawca;
  final String stawkaZaFrachtEuro;
  final String kosztAgencji;
  final String nrRejAuta;
  final String uwagi;
  final String firmaTransportowa;
  final String fvZaTransport;
  final String agencjaCelna;
  final String fvOdAgencji;
  final String iloscKgAuto;
  final String kursEur;
  final List<GoodItem> goods;

  bool get isInTransit => !sad || !zc299291;

  bool get hasTransportInvoice => fvZaTransport.trim().isNotEmpty;

  TruckStatus get status {
    if (!isInTransit) return TruckStatus.completed;
    if (!dok) return TruckStatus.missingDocs;
    if (!hasTransportInvoice) return TruckStatus.missingTransportInvoice;
    return TruckStatus.readyInTransit;
  }

  String get goodsSummary =>
      goods.map((g) => g.towar).where((t) => t.isNotEmpty).join(', ');

  int get totalPalettes => goods.fold<int>(
        0,
        (sum, g) => sum + (int.tryParse(g.iloscPalet.trim()) ?? 0),
      );

  factory Truck.fromRow(Map<String, dynamic> row, List<GoodItem> goods) {
    return Truck(
      id: row['id']?.toString() ?? '',
      dataZaladunku: parseNullableDate(row['data_zaladunku']),
      dataRozladunku: parseNullableDate(row['data_rozladunku']),
      dok: parseBool(row['dok']),
      sad: parseBool(row['sad']),
      zc299291: parseBool(row['zc_299_291']),
      czyKg: parseBool(row['czy_kg']),
      czyWnt: parseBool(row['czy_wnt']),
      dostawca: row['dostawca']?.toString() ?? '',
      stawkaZaFrachtEuro: row['stawka_za_fracht_euro']?.toString() ?? '',
      kosztAgencji: row['koszt_agencji']?.toString() ?? '',
      nrRejAuta: row['nr_rej_auta']?.toString() ?? '',
      uwagi: row['uwagi']?.toString() ?? '',
      firmaTransportowa: row['firma_transportowa']?.toString() ?? '',
      fvZaTransport: row['fv_za_transport']?.toString() ?? '',
      agencjaCelna: row['agencja_celna']?.toString() ?? '',
      fvOdAgencji: row['fv_od_agencji']?.toString() ?? '',
      iloscKgAuto: row['ilosc_kg_auto']?.toString() ?? '',
      kursEur: row['kurs_eur']?.toString() ?? '',
      goods: goods,
    );
  }

  /// Returns the display/raw string value for a column on `trucks`.
  String valueForColumn(String columnName) {
    return switch (columnName) {
      'id' => id,
      'data_zaladunku' =>
        dataZaladunku != null ? dataZaladunku!.toIso8601String().split('T').first : '',
      'data_rozladunku' =>
        dataRozladunku != null ? dataRozladunku!.toIso8601String().split('T').first : '',
      'dok' => dok ? '1' : '0',
      'sad' => sad ? '1' : '0',
      'zc_299_291' => zc299291 ? '1' : '0',
      'czy_kg' => czyKg ? '1' : '0',
      'czy_wnt' => czyWnt ? '1' : '0',
      'dostawca' => dostawca,
      'stawka_za_fracht_euro' => stawkaZaFrachtEuro,
      'koszt_agencji' => kosztAgencji,
      'nr_rej_auta' => nrRejAuta,
      'uwagi' => uwagi,
      'firma_transportowa' => firmaTransportowa,
      'fv_za_transport' => fvZaTransport,
      'agencja_celna' => agencjaCelna,
      'fv_od_agencji' => fvOdAgencji,
      'ilosc_kg_auto' => iloscKgAuto,
      'kurs_eur' => kursEur,
      _ => '',
    };
  }

  Truck copyWith({
    String? id,
    DateTime? dataZaladunku,
    bool clearDataZaladunku = false,
    DateTime? dataRozladunku,
    bool clearDataRozladunku = false,
    bool? dok,
    bool? sad,
    bool? zc299291,
    bool? czyKg,
    bool? czyWnt,
    String? dostawca,
    String? stawkaZaFrachtEuro,
    String? kosztAgencji,
    String? nrRejAuta,
    String? uwagi,
    String? firmaTransportowa,
    String? fvZaTransport,
    String? agencjaCelna,
    String? fvOdAgencji,
    String? iloscKgAuto,
    String? kursEur,
    List<GoodItem>? goods,
  }) {
    return Truck(
      id: id ?? this.id,
      dataZaladunku: clearDataZaladunku ? null : (dataZaladunku ?? this.dataZaladunku),
      dataRozladunku: clearDataRozladunku ? null : (dataRozladunku ?? this.dataRozladunku),
      dok: dok ?? this.dok,
      sad: sad ?? this.sad,
      zc299291: zc299291 ?? this.zc299291,
      czyKg: czyKg ?? this.czyKg,
      czyWnt: czyWnt ?? this.czyWnt,
      dostawca: dostawca ?? this.dostawca,
      stawkaZaFrachtEuro: stawkaZaFrachtEuro ?? this.stawkaZaFrachtEuro,
      kosztAgencji: kosztAgencji ?? this.kosztAgencji,
      nrRejAuta: nrRejAuta ?? this.nrRejAuta,
      uwagi: uwagi ?? this.uwagi,
      firmaTransportowa: firmaTransportowa ?? this.firmaTransportowa,
      fvZaTransport: fvZaTransport ?? this.fvZaTransport,
      agencjaCelna: agencjaCelna ?? this.agencjaCelna,
      fvOdAgencji: fvOdAgencji ?? this.fvOdAgencji,
      iloscKgAuto: iloscKgAuto ?? this.iloscKgAuto,
      kursEur: kursEur ?? this.kursEur,
      goods: goods ?? this.goods,
    );
  }
}

/// Converts MySQL boolean representations (`1`, `true`, `'1'`) safely.
bool parseBool(dynamic value) {
  if (value == null) return false;
  if (value is bool) return value;
  if (value is num) return value == 1;
  final str = value.toString().trim().toLowerCase();
  return str == '1' || str == 'true';
}

int? parseNullableInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString());
}

DateTime? parseNullableDate(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  return DateTime.tryParse(value.toString());
}

/// Sorts truck IDs numerically by their trailing segment (e.g. `2024-12` > `2024-2`)
/// so newest shipments appear first instead of lexicographical order.
int compareTruckIdsDesc(String a, String b) {
  final numA = int.tryParse(a.split(' ').first.split('-').last) ?? -1;
  final numB = int.tryParse(b.split(' ').first.split('-').last) ?? -1;
  if (numA != numB) return numB.compareTo(numA);
  return b.compareTo(a);
}

/// Material You friendly status palette used across dashboard, calendar, and badges.
extension TruckStatusUi on TruckStatus {
  String get label => switch (this) {
        TruckStatus.completed => 'Zakończone',
        TruckStatus.missingDocs => 'Niewysłane dokumenty',
        TruckStatus.missingTransportInvoice => 'Brak FV za transport',
        TruckStatus.readyInTransit => 'Gotowe, w drodze',
      };

  Color containerColor(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    return switch (this) {
      TruckStatus.completed =>
        isDark ? scheme.surfaceContainerHighest : const Color(0xFFDFE3EC),
      TruckStatus.missingDocs =>
        isDark ? scheme.errorContainer : const Color(0xFFFFB4AB),
      TruckStatus.missingTransportInvoice =>
        isDark ? const Color(0xFF4D3B00) : const Color(0xFFFFDF66),
      TruckStatus.readyInTransit =>
        isDark ? const Color(0xFF144722) : const Color(0xFF9DE2AC),
    };
  }

  Color onContainerColor(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    return switch (this) {
      TruckStatus.completed =>
        isDark ? scheme.onSurfaceVariant : const Color(0xFF2D3440),
      TruckStatus.missingDocs =>
        isDark ? scheme.onErrorContainer : const Color(0xFF600004),
      TruckStatus.missingTransportInvoice =>
        isDark ? const Color(0xFFFFDF8E) : const Color(0xFF3E2D00),
      TruckStatus.readyInTransit =>
        isDark ? const Color(0xFFB5F0C1) : const Color(0xFF063815),
    };
  }

  Color accentColor(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    return switch (this) {
      TruckStatus.completed => scheme.outline,
      TruckStatus.missingDocs => scheme.error,
      TruckStatus.missingTransportInvoice =>
        isDark ? const Color(0xFFF5C342) : const Color(0xFFB58100),
      TruckStatus.readyInTransit =>
        isDark ? const Color(0xFF66BB6A) : const Color(0xFF2E7D32),
    };
  }

  IconData get icon => switch (this) {
        TruckStatus.completed => Icons.check_circle_outline,
        TruckStatus.missingDocs => Icons.description_outlined,
        TruckStatus.missingTransportInvoice => Icons.receipt_long_outlined,
        TruckStatus.readyInTransit => Icons.local_shipping_outlined,
      };
}
