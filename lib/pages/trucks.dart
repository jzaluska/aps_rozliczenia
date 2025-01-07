import 'package:aps_rozliczenia/helpers/custom_data_table.dart';
import 'package:flutter/material.dart';
import '../helpers/truck_operations.dart';

class Trucks extends StatefulWidget {
  const Trucks({super.key});

  @override
  _TrucksState createState() => _TrucksState();
}

class _TrucksState extends State<Trucks> with TruckOperations<Trucks> {

  final Map<String, String> columnNames = {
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
    'uwagi': 'Uwagi',
    'towar': 'Towary',
    'ilosc_palet': 'il. pal.',
    'cena': 'Ceny',
    'edytuj_towary': 'ed. towary',
    'usun': 'Usuń',
  };

  @override
  Widget build(BuildContext context) {
    return CustomDataTable(columnNames: columnNames);
  }
}
