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
    'data_zaladunku': 'Data Załadunku',
    'dostawca': 'Dostawca',
    'firma_transportowa': 'Firma Transportowa',
    'stawka_za_fracht_euro': 'Transport [€]',
    'nr_rej_auta': 'Nr Rej Auta',
    'fv_za_transport': 'FV Transport',
    'data_rozladunku': 'Data Rozładunku',
    'agencja_celna': 'Agencja Celna',
    'dok': 'Dok',
    'fv_od_agencji': 'FV Agencja',
    'sad': 'SAD',
    'zc_299_291': 'ZC 299/291',
    'uwagi': 'Uwagi',
    'towar': 'Towary',
    'ilosc_palet': 'Ilość Palet',
    'cena': 'Ceny',
    'edytuj_towary': 'Ed. Towary',
    'usun': 'Usuń',
  };

  @override
  Widget build(BuildContext context) {
    return CustomDataTable(columnNames: columnNames);
  }
}
