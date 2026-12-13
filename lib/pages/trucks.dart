import 'package:material_ui/material_ui.dart';

import '../state/app_navigation.dart';
import '../state/app_settings.dart';
import '../widgets/custom_data_table.dart';

/// Full shipment management table (`Auta` tab).
class TrucksPage extends StatelessWidget {
  const TrucksPage({
    super.key,
    this.settingsController,
  });

  final AppSettingsController? settingsController;

  static const Map<String, String> _columnNames = {
    'id': 'ID',
    'data_zaladunku': 'Data zał.',
    'dostawca': 'Dostawca',
    'firma_transportowa': 'Firma trans.',
    'stawka_za_fracht_euro': 'Transport [€]',
    'nr_rej_auta': 'Nr rej auta',
    'fv_za_transport': 'FV transport',
    'data_rozladunku': 'Data rozł.',
    'agencja_celna': 'Ag. celna',
    'dok': 'Dok',
    'fv_od_agencji': 'FV agencja',
    'sad': 'SAD',
    'zc_299_291': 'ZC 299/1',
    'dojechalo': 'Dojechało',
    'uwagi': 'Uwagi',
    'towar': 'Towary',
    'ilosc_palet': 'Il. pal.',
    'cena': 'Ceny [€]',
    'edytuj_towary': 'Ed. towary',
    'akcje': 'Anuluj / Usuń',
  };

  @override
  Widget build(BuildContext context) {
    return CustomDataTable(
      title: 'Auta',
      tableId: 'trucks',
      columnNames: _columnNames,
      tabIndex: AppTabIndex.trucks,
      settingsController: settingsController,
    );
  }
}
