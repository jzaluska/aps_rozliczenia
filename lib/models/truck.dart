import 'package:material_ui/material_ui.dart';

/// Semantic delivery & customs status of a truck, used for dashboard counters,
/// calendar color-coding, and table filtering.
enum TruckStatus {
  /// SAD, ZC customs documents, and truck arrival (`dojechalo`) are all completed.
  completed,

  /// In transit, but base shipping documents (`dok`) have not been sent yet.
  missingDocs,

  /// In transit with `dok` ready, but transport invoice (`fv_za_transport`) is missing.
  missingTransportInvoice,

  /// In transit with both `dok` and transport invoice present.
  readyInTransit,

  /// Shipment cancelled; greyed out on operational lists and hidden from pricing/profit views.
  cancelled,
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
    this.cenaSprzedazy = '',
    this.cenaSprzedazyJednostka = 'kg',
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
  final String cenaSprzedazy;
  final String cenaSprzedazyJednostka;

  factory GoodItem.fromRow(Map<String, dynamic> row, String truckId) {
    final rawUnit = row['cena_sprzedazy_jednostka']?.toString().trim() ?? '';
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
      cenaSprzedazy: row['cena_sprzedazy']?.toString() ?? '',
      cenaSprzedazyJednostka: rawUnit == 'op' ? 'op' : 'kg',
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
      'cena_sprzedazy' => cenaSprzedazy,
      'cena_sprzedazy_jednostka' => cenaSprzedazyJednostka,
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
    String? cenaSprzedazy,
    String? cenaSprzedazyJednostka,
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
      cenaSprzedazy: cenaSprzedazy ?? this.cenaSprzedazy,
      cenaSprzedazyJednostka:
          cenaSprzedazyJednostka ?? this.cenaSprzedazyJednostka,
    );
  }

  /// Returns a copy with [columnName] updated to [value] for optimistic UI updates.
  GoodItem withColumnValue(String columnName, dynamic value) {
    final str = value == null ? '' : value.toString().trim();
    return switch (columnName) {
      'towar' => copyWith(towar: str),
      'cena' => copyWith(cena: str),
      'ilosc_palet' => copyWith(iloscPalet: str),
      'ilosc_kg_w_op' => copyWith(iloscKgWOp: str),
      'ilosc_opakowan' => copyWith(iloscOpakowan: str),
      'ilosc_kg' => copyWith(iloscKg: str),
      'cena_opakowanie' => copyWith(cenaOpakowanie: str),
      'cena_pl' => copyWith(cenaPl: str),
      'cena_sprzedazy' => copyWith(cenaSprzedazy: str),
      'cena_sprzedazy_jednostka' =>
        copyWith(cenaSprzedazyJednostka: str == 'op' ? 'op' : 'kg'),
      _ => this,
    };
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
    this.dojechalo = false,
    this.czyKg = false,
    this.vatTransport = false,
    this.anulowane = false,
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
    this.nrPz = '',
    this.korekta = '',
    this.korektaNotatka = '',
    this.zyskReczny = '',
    this.zyskRecznyNotatka = '',
    this.goods = const [],
  });

  final String id;
  final DateTime? dataZaladunku;
  final DateTime? dataRozladunku;
  final bool dok;
  final bool sad;
  final bool zc299291;
  final bool dojechalo;
  final bool czyKg;
  final bool vatTransport;
  final bool anulowane;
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
  final String nrPz;
  final String korekta;
  final String korektaNotatka;
  final String zyskReczny;
  final String zyskRecznyNotatka;
  final List<GoodItem> goods;

  static final Expando<String> _goodsSummaryCache = Expando<String>();
  static final Expando<String> _searchTextCache = Expando<String>();

  bool get isInTransit => !anulowane && (!sad || !zc299291 || !dojechalo);

  bool get hasTransportInvoice => fvZaTransport.trim().isNotEmpty;

  TruckStatus get status {
    if (anulowane) return TruckStatus.cancelled;
    if (!isInTransit) return TruckStatus.completed;
    if (!dok) return TruckStatus.missingDocs;
    if (!hasTransportInvoice) return TruckStatus.missingTransportInvoice;
    return TruckStatus.readyInTransit;
  }

  /// True when the truck has arrived (`dojechalo`) with base docs and transport
  /// invoice ready, but still awaits customs agency documents (`!sad || !zc299291`).
  ///
  /// Used strictly for dark-grey visual styling so it isn't mistaken for green
  /// "Gotowe, w drodze" without altering status counters or filters.
  bool get isArrivedAwaitingAgencyDocs =>
      !anulowane &&
      dojechalo &&
      dok &&
      hasTransportInvoice &&
      (!sad || !zc299291);

  String get visualStatusLabel => isArrivedAwaitingAgencyDocs
      ? 'Dojechało, brak dok. od agencji'
      : status.label;

  static Color arrivedAwaitingAgencyBg(ColorScheme scheme) =>
      scheme.brightness == Brightness.dark
          ? const Color(0xFF3E444D)
          : const Color(0xFF4A5058);

  static Color arrivedAwaitingAgencyFg(ColorScheme scheme) =>
      scheme.brightness == Brightness.dark
          ? const Color(0xFFE5E7EB)
          : const Color(0xFFF3F4F6);

  Color visualStatusContainerColor(ColorScheme scheme) =>
      isArrivedAwaitingAgencyDocs
          ? arrivedAwaitingAgencyBg(scheme)
          : status.containerColor(scheme);

  Color visualStatusOnContainerColor(ColorScheme scheme) =>
      isArrivedAwaitingAgencyDocs
          ? arrivedAwaitingAgencyFg(scheme)
          : status.onContainerColor(scheme);

  IconData get visualStatusIcon => isArrivedAwaitingAgencyDocs
      ? Icons.hourglass_top_rounded
      : status.icon;

  String get goodsSummary => _goodsSummaryCache[this] ??=
      goods.map((g) => g.towar).where((t) => t.isNotEmpty).join(', ');

  String get _searchText => _searchTextCache[this] ??=
      '${id.toLowerCase()}\u0000'
      '${nrRejAuta.toLowerCase()}\u0000'
      '${dostawca.toLowerCase()}\u0000'
      '${firmaTransportowa.toLowerCase()}\u0000'
      '${uwagi.toLowerCase()}\u0000'
      '${nrPz.toLowerCase()}\u0000'
      '${goodsSummary.toLowerCase()}';

  bool matchesSearch(
    String lowerTrimmedQuery, {
    bool includeTransportAndNotes = false,
    bool includePz = false,
  }) {
    if (lowerTrimmedQuery.isEmpty) return true;
    if (includeTransportAndNotes && includePz) {
      return _searchText.contains(lowerTrimmedQuery);
    }
    if (id.toLowerCase().contains(lowerTrimmedQuery) ||
        nrRejAuta.toLowerCase().contains(lowerTrimmedQuery) ||
        dostawca.toLowerCase().contains(lowerTrimmedQuery) ||
        goodsSummary.toLowerCase().contains(lowerTrimmedQuery)) {
      return true;
    }
    if (includeTransportAndNotes &&
        (firmaTransportowa.toLowerCase().contains(lowerTrimmedQuery) ||
            uwagi.toLowerCase().contains(lowerTrimmedQuery))) {
      return true;
    }
    if (includePz && nrPz.toLowerCase().contains(lowerTrimmedQuery)) {
      return true;
    }
    return false;
  }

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
      zc299291: parseBool(row['zc'] ?? row['zc_299_291']),
      dojechalo: parseBool(row['dojechalo']),
      czyKg: parseBool(row['czy_kg']),
      vatTransport: parseBool(row['vat_transport'] ?? row['czy_wnt']),
      anulowane: parseBool(row['anulowane']),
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
      nrPz: row['nr_pz']?.toString() ?? '',
      korekta: row['korekta']?.toString() ?? '',
      korektaNotatka: row['korekta_notatka']?.toString() ?? '',
      zyskReczny: row['zysk_reczny']?.toString() ?? '',
      zyskRecznyNotatka: row['zysk_reczny_notatka']?.toString() ?? '',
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
      'zc' || 'zc_299_291' => zc299291 ? '1' : '0',
      'dojechalo' => dojechalo ? '1' : '0',
      'czy_kg' => czyKg ? '1' : '0',
      'vat_transport' || 'czy_wnt' => vatTransport ? '1' : '0',
      'anulowane' => anulowane ? '1' : '0',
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
      'nr_pz' => nrPz,
      'korekta' => korekta,
      'korekta_notatka' => korektaNotatka,
      'zysk_reczny' => zyskReczny,
      'zysk_reczny_notatka' => zyskRecznyNotatka,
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
    bool? dojechalo,
    bool? czyKg,
    bool? vatTransport,
    bool? anulowane,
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
    String? nrPz,
    String? korekta,
    String? korektaNotatka,
    String? zyskReczny,
    String? zyskRecznyNotatka,
    List<GoodItem>? goods,
  }) {
    return Truck(
      id: id ?? this.id,
      dataZaladunku: clearDataZaladunku ? null : (dataZaladunku ?? this.dataZaladunku),
      dataRozladunku: clearDataRozladunku ? null : (dataRozladunku ?? this.dataRozladunku),
      dok: dok ?? this.dok,
      sad: sad ?? this.sad,
      zc299291: zc299291 ?? this.zc299291,
      dojechalo: dojechalo ?? this.dojechalo,
      czyKg: czyKg ?? this.czyKg,
      vatTransport: vatTransport ?? this.vatTransport,
      anulowane: anulowane ?? this.anulowane,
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
      nrPz: nrPz ?? this.nrPz,
      korekta: korekta ?? this.korekta,
      korektaNotatka: korektaNotatka ?? this.korektaNotatka,
      zyskReczny: zyskReczny ?? this.zyskReczny,
      zyskRecznyNotatka: zyskRecznyNotatka ?? this.zyskRecznyNotatka,
      goods: goods ?? this.goods,
    );
  }

  /// Returns a copy with [columnName] updated to [value] for optimistic UI updates.
  Truck withColumnValue(String columnName, dynamic value) {
    final str = value == null ? '' : value.toString().trim();
    return switch (columnName) {
      'data_zaladunku' => () {
          final parsed = parseNullableDate(value);
          return parsed == null
              ? copyWith(clearDataZaladunku: true)
              : copyWith(dataZaladunku: parsed);
        }(),
      'data_rozladunku' => () {
          final parsed = parseNullableDate(value);
          return parsed == null
              ? copyWith(clearDataRozladunku: true)
              : copyWith(dataRozladunku: parsed);
        }(),
      'dok' => copyWith(dok: parseBool(value)),
      'sad' => copyWith(sad: parseBool(value)),
      'zc' || 'zc_299_291' => copyWith(zc299291: parseBool(value)),
      'dojechalo' => copyWith(dojechalo: parseBool(value)),
      'czy_kg' => copyWith(czyKg: parseBool(value)),
      'vat_transport' || 'czy_wnt' => copyWith(vatTransport: parseBool(value)),
      'anulowane' => copyWith(anulowane: parseBool(value)),
      'dostawca' => copyWith(dostawca: str),
      'stawka_za_fracht_euro' => copyWith(stawkaZaFrachtEuro: str),
      'koszt_agencji' => copyWith(kosztAgencji: str),
      'nr_rej_auta' => copyWith(nrRejAuta: str),
      'uwagi' => copyWith(uwagi: str),
      'firma_transportowa' => copyWith(firmaTransportowa: str),
      'fv_za_transport' => copyWith(fvZaTransport: str),
      'agencja_celna' => copyWith(agencjaCelna: str),
      'fv_od_agencji' => copyWith(fvOdAgencji: str),
      'ilosc_kg_auto' => copyWith(iloscKgAuto: str),
      'kurs_eur' => copyWith(kursEur: str),
      'nr_pz' => copyWith(nrPz: str),
      'korekta' => copyWith(korekta: str),
      'korekta_notatka' => copyWith(korektaNotatka: str),
      'zysk_reczny' => copyWith(zyskReczny: str),
      'zysk_reczny_notatka' => copyWith(zyskRecznyNotatka: str),
      _ => this,
    };
  }
}

/// Deep content comparison for two [GoodItem] records.
bool goodItemDataEquals(GoodItem a, GoodItem b) {
  if (identical(a, b)) return true;
  return a.id == b.id &&
      a.truckId == b.truckId &&
      a.towar == b.towar &&
      a.cena == b.cena &&
      a.iloscPalet == b.iloscPalet &&
      a.iloscKgWOp == b.iloscKgWOp &&
      a.iloscOpakowan == b.iloscOpakowan &&
      a.iloscKg == b.iloscKg &&
      a.cenaOpakowanie == b.cenaOpakowanie &&
      a.cenaPl == b.cenaPl &&
      a.cenaSprzedazy == b.cenaSprzedazy &&
      a.cenaSprzedazyJednostka == b.cenaSprzedazyJednostka;
}

/// Deep content comparison for two [Truck] records including their ordered goods.
bool truckDataEquals(Truck a, Truck b) {
  if (identical(a, b)) return true;
  if (a.id != b.id ||
      a.dataZaladunku != b.dataZaladunku ||
      a.dataRozladunku != b.dataRozladunku ||
      a.dok != b.dok ||
      a.sad != b.sad ||
      a.zc299291 != b.zc299291 ||
      a.dojechalo != b.dojechalo ||
      a.czyKg != b.czyKg ||
      a.vatTransport != b.vatTransport ||
      a.anulowane != b.anulowane ||
      a.dostawca != b.dostawca ||
      a.stawkaZaFrachtEuro != b.stawkaZaFrachtEuro ||
      a.kosztAgencji != b.kosztAgencji ||
      a.nrRejAuta != b.nrRejAuta ||
      a.uwagi != b.uwagi ||
      a.firmaTransportowa != b.firmaTransportowa ||
      a.fvZaTransport != b.fvZaTransport ||
      a.agencjaCelna != b.agencjaCelna ||
      a.fvOdAgencji != b.fvOdAgencji ||
      a.iloscKgAuto != b.iloscKgAuto ||
      a.kursEur != b.kursEur ||
      a.nrPz != b.nrPz ||
      a.korekta != b.korekta ||
      a.korektaNotatka != b.korektaNotatka ||
      a.zyskReczny != b.zyskReczny ||
      a.zyskRecznyNotatka != b.zyskRecznyNotatka ||
      a.goods.length != b.goods.length) {
    return false;
  }
  for (var i = 0; i < a.goods.length; i++) {
    if (!goodItemDataEquals(a.goods[i], b.goods[i])) {
      return false;
    }
  }
  return true;
}

/// Deep content comparison for two ordered [Truck] lists.
bool trucksDataEquals(List<Truck> a, List<Truck> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!truckDataEquals(a[i], b[i])) return false;
  }
  return true;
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

final RegExp _truckIdLeadingDigitsRegex = RegExp(r'^(\d+)(.*)$');
final RegExp _truckIdFallbackDigitsRegex = RegExp(r'(\d+)([^\d]*)$');
final RegExp _truckIdWhitespaceRegex = RegExp(r'\s+');
final RegExp _nextTruckIdRegex = RegExp(r'^(.*?)(\d+)$');

/// Pre-parsed numeric sort key for a truck identifier.
class TruckIdSortKey implements Comparable<TruckIdSortKey> {
  const TruckIdSortKey({
    required this.number,
    required this.suffix,
    required this.prefix,
    required this.rawLower,
    required this.raw,
  });

  final int number;
  final String suffix;
  final String prefix;
  final String rawLower;
  final String raw;

  @override
  int compareTo(TruckIdSortKey other) {
    if (number != other.number) return other.number.compareTo(number);
    if (suffix != other.suffix) return other.suffix.compareTo(suffix);
    if (prefix != other.prefix) return other.prefix.compareTo(prefix);
    final lowerCmp = other.rawLower.compareTo(rawLower);
    if (lowerCmp != 0) return lowerCmp;
    return other.raw.compareTo(raw);
  }
}

TruckIdSortKey parseTruckIdSortKey(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return TruckIdSortKey(
      number: -1,
      suffix: '',
      prefix: '',
      rawLower: '',
      raw: raw,
    );
  }

  final firstToken = trimmed.split(_truckIdWhitespaceRegex).first;
  final segments = firstToken.split('-');

  // Scan hyphen-separated segments from right to left so IDs with letter
  // suffixes (e.g. `A-28A`, `A-28B`, `A-28C`, `A-28-A`, `A-28/2`) still sort
  // by their numeric sequence number (`28`) rather than falling back to `-1`.
  for (var i = segments.length - 1; i >= 0; i--) {
    final match = _truckIdLeadingDigitsRegex.firstMatch(segments[i]);
    if (match != null) {
      final number = int.tryParse(match.group(1)!) ?? -1;
      final trailingInSegment = match.group(2) ?? '';
      final extraSegments =
          i + 1 < segments.length ? segments.sublist(i + 1).join('-') : '';
      final suffix = extraSegments.isEmpty
          ? trailingInSegment
          : (trailingInSegment.isEmpty
              ? extraSegments
              : '$trailingInSegment-$extraSegments');
      final prefix = i > 0 ? segments.sublist(0, i).join('-') : '';
      return TruckIdSortKey(
        number: number,
        suffix: suffix.toLowerCase(),
        prefix: prefix.toLowerCase(),
        rawLower: trimmed.toLowerCase(),
        raw: raw,
      );
    }
  }

  // Fallback for IDs without a hyphen before digits (e.g. `A28A`).
  final fallback = _truckIdFallbackDigitsRegex.firstMatch(firstToken);
  if (fallback != null) {
    final number = int.tryParse(fallback.group(1)!) ?? -1;
    final suffix = (fallback.group(2) ?? '').toLowerCase();
    final prefix = firstToken.substring(0, fallback.start).toLowerCase();
    return TruckIdSortKey(
      number: number,
      suffix: suffix,
      prefix: prefix,
      rawLower: trimmed.toLowerCase(),
      raw: raw,
    );
  }

  return TruckIdSortKey(
    number: -1,
    suffix: '',
    prefix: firstToken.toLowerCase(),
    rawLower: trimmed.toLowerCase(),
    raw: raw,
  );
}

/// Sorts [trucks] in place numerically descending by ID using a Schwarzian
/// transform so sort keys are parsed once per truck (`O(N)` instead of `O(N log N)`).
void sortTrucksByIdDesc(List<Truck> trucks) {
  if (trucks.length <= 1) return;
  final keyed = [
    for (final truck in trucks)
      (truck: truck, key: parseTruckIdSortKey(truck.id)),
  ]..sort((a, b) => a.key.compareTo(b.key));
  for (var i = 0; i < keyed.length; i++) {
    trucks[i] = keyed[i].truck;
  }
}

/// Suggests the next unused sequential truck ID (e.g. `A-142` -> `A-143`).
String suggestNextTruckId(List<Truck> trucks) {
  if (trucks.isEmpty) return 'A-1';
  final existingLower = <String>{};
  String? bestPrefix;
  var bestNumber = -1;
  var bestPadWidth = 0;

  for (final truck in trucks) {
    final id = truck.id.trim();
    if (id.isEmpty) continue;
    existingLower.add(id.toLowerCase());

    final key = parseTruckIdSortKey(id);
    if (key.number < 0) continue;

    final match = _nextTruckIdRegex.firstMatch(id);
    final rawPrefix = match?.group(1) ??
        (key.prefix.isNotEmpty ? '${key.prefix.toUpperCase()}-' : 'A-');
    final digitsRaw = match?.group(2) ?? '';
    final padWidth =
        digitsRaw.length > 1 && digitsRaw.startsWith('0') ? digitsRaw.length : 0;

    if (key.number > bestNumber) {
      bestNumber = key.number;
      bestPrefix = rawPrefix;
      bestPadWidth = padWidth;
    }
  }

  if (bestNumber < 0) return 'A-1';
  final prefix = bestPrefix ?? 'A-';
  var nextNum = bestNumber + 1;
  while (true) {
    final numText = bestPadWidth > 0
        ? nextNum.toString().padLeft(bestPadWidth, '0')
        : nextNum.toString();
    final candidate = '$prefix$numText';
    if (!existingLower.contains(candidate.toLowerCase())) {
      return candidate;
    }
    nextNum++;
  }
}

/// Sorts truck IDs numerically by their sequence number (e.g. `A-29` > `A-28C` >
/// `A-28B` > `A-28A` > `A-28` > `A-27` and `2025-12` > `2025-2`) so newest
/// shipments appear first instead of lexicographical order.
int compareTruckIdsDesc(String a, String b) =>
    parseTruckIdSortKey(a).compareTo(parseTruckIdSortKey(b));

/// Material You friendly status palette used across dashboard, calendar, and badges.
extension TruckStatusUi on TruckStatus {
  String get label => switch (this) {
        TruckStatus.completed => 'Zakończone',
        TruckStatus.missingDocs => 'Niewysłane dokumenty',
        TruckStatus.missingTransportInvoice => 'Brak FV za transport',
        TruckStatus.readyInTransit => 'Gotowe, w drodze',
        TruckStatus.cancelled => 'Anulowane',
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
      TruckStatus.cancelled =>
        isDark ? const Color(0xFF2F3136) : const Color(0xFFE4E6EA),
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
      TruckStatus.cancelled =>
        isDark ? const Color(0xFF9EA3AC) : const Color(0xFF5F6368),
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
      TruckStatus.cancelled => scheme.outline,
    };
  }

  IconData get icon => switch (this) {
        TruckStatus.completed => Icons.check_circle_outline,
        TruckStatus.missingDocs => Icons.description_outlined,
        TruckStatus.missingTransportInvoice => Icons.receipt_long_outlined,
        TruckStatus.readyInTransit => Icons.local_shipping_outlined,
        TruckStatus.cancelled => Icons.cancel_outlined,
      };
}
