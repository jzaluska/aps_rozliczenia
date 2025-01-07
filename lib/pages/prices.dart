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
    'data_zaladunku': 'Data załadunku',
    'dostawca': 'Dostawca',
    'stawka_za_fracht_euro': 'Transport [€]',
    'nr_rej_auta': 'Nr rej auta',
    'uwagi': 'Uwagi',
    'towar': 'Towary',
    'ilosc_palet': 'Ilość palet',
    'cena': 'Cena',
    'ilosc_kg_w_op': 'KG w opak.',
    'ilosc_opakowan': 'il. opak.',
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
