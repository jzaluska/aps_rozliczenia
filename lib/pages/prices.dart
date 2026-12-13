import 'package:material_ui/material_ui.dart';

import '../state/app_navigation.dart';
import '../state/app_settings.dart';
import '../widgets/custom_data_table.dart';

/// Purchase & landed-cost settlement table (`Zakup` tab).
class TruckPricesPage extends StatelessWidget {
  const TruckPricesPage({
    super.key,
    this.settingsController,
  });

  final AppSettingsController? settingsController;

  static const Map<String, String> _columnNames = {
    'id': 'ID',
    'data_zaladunku': 'Data załadunku',
    'dostawca': 'Dostawca',
    'stawka_za_fracht_euro': 'Transport [€]',
    'koszt_agencji': 'Agencja [zł]',
    'vat_transport': 'VAT na transport',
    'uwagi': 'Uwagi',
    'towar': 'Towary',
    'ilosc_palet': 'Palety',
    'ilosc_opakowan': 'Opak.',
    'ilosc_kg': 'Kg',
    'cena': 'Cena [€]',
    'kurs_eur': 'Kurs EUR',
    'cena_pl': 'Cena PL / kg',
    'cena_opakowanie': 'Cena PL / op.',
    'rozlicz': 'Rozlicz',
  };

  @override
  Widget build(BuildContext context) {
    return CustomDataTable(
      title: 'Zakup i kalkulacja cen',
      tableId: 'prices',
      columnNames: _columnNames,
      showStatusFilters: false,
      useProduceIconsForGoods: true,
      tabIndex: AppTabIndex.prices,
      settingsController: settingsController,
    );
  }
}
