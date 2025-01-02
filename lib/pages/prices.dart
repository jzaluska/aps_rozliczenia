import 'package:flutter/material.dart';
import '../helpers/custom_data_table.dart';
import '../helpers/truck_operations.dart';

class TruckPrices extends StatefulWidget {
  const TruckPrices({super.key});

  @override
  _TruckPricesState createState() => _TruckPricesState();
}

class _TruckPricesState extends State<TruckPrices> with TruckOperations<TruckPrices> {
  final Map<String, String> columnNames = {
    'id': 'ID',
    'data_zaladunku': 'Data Załadunku',
    'dostawca': 'Dostawca',
    'stawka_za_fracht_euro': 'Transport [€]',
    'nr_rej_auta': 'Nr Rej Auta',
    'uwagi': 'Uwagi',
    'towar': 'Towary',
    'ilosc_palet': 'Ilość Palet',
    'cena': 'Cena',
    'ilosc_kg_w_op': 'KG w Opakowaniu',
    'ilosc_opakowan': 'Ilość Opakowań',
    'czy_kg': 'Na KG?',
    'ilosc_kg_auto': 'KG w aucie',
    'kurs_eur': 'Kurs EUR',
    'cena_pl': 'Cena PL',
  };

  @override
  Widget build(BuildContext context) {
    return CustomDataTable(columnNames: columnNames);
  }
}
