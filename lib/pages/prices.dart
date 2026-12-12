import 'package:material_ui/material_ui.dart';

import '../state/app_navigation.dart';
import '../widgets/custom_data_table.dart';

/// Purchase & landed-cost settlement table (`Zakup` tab).
class TruckPricesPage extends StatelessWidget {
  const TruckPricesPage({super.key});

  static const Map<String, String> _columnNames = {
    'id': 'ID',
    'data_zaladunku': 'Data załadunku',
    'dostawca': 'Dostawca',
    'stawka_za_fracht_euro': 'Transport [€]',
    'koszt_agencji': 'Agencja [zł]',
    'vat_transport': 'VAT na transport',
    'nr_rej_auta': 'Nr rej auta',
    'uwagi': 'Uwagi',
    'towar': 'Towary',
    'ilosc_palet': 'Palety',
    'cena': 'Cena [€]',
    'kurs_eur': 'Kurs EUR',
    'cena_pl': 'Cena PL / kg',
    'cena_opakowanie': 'Cena PL / op.',
    'rozlicz': 'Rozlicz',
  };

  @override
  Widget build(BuildContext context) {
    return const CustomDataTable(
      title: 'Zakup i kalkulacja cen',
      columnNames: _columnNames,
      showStatusFilters: false,
      useProduceIconsForGoods: true,
      tabIndex: AppTabIndex.prices,
    );
  }
}
