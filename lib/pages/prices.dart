import 'package:flutter/material.dart';

import '../dialogs/calculate_price.dart';
import '../helpers/custom_cell.dart';
import '../helpers/truck_operations.dart';

class TruckPrices extends StatefulWidget {
  const TruckPrices({super.key});

  @override
  _TruckPricesState createState() => _TruckPricesState();
}

class _TruckPricesState extends State<TruckPrices> with TruckOperations<TruckPrices> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    trucksData = fetchTrucksData();
  }

  void _showPriceDialog(String rowId, String towar) {
    showDialog(
      context: context,
      builder: (context) {
        return CalculatePriceDialog(rowId: rowId, towar: towar);
      },
    );
  }

  final Map<String, String> columnNames = {
    'id': 'ID',
    'data_zaladunku': 'Data Załadunku',
    'dostawca': 'Dostawca',
    'stawka_za_fracht_euro': 'Transport [€]',
    'nr_rej_auta': 'Nr Rej Auta',
    'uwagi': 'Uwagi',
    'towary': 'Towary',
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
    return Scaffold(
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: trucksData,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          } else if (snapshot.hasError) {
            return Center(child: Text('Error: ${snapshot.error}'));
          } else if (!snapshot.hasData || snapshot.data!.isEmpty) {
            return const Center(child: Text('Brak danych'));
          } else {
            final data = snapshot.data!;
            final groupedData = <String, Map<String, dynamic>>{};

            data.sort((a, b) {
              final numA = int.tryParse(a['id'].split(' ').first.split('-').last) ?? 0;
              final numB = int.tryParse(b['id'].split(' ').first.split('-').last) ?? 0;
              return numB.compareTo(numA); // Sort in descending order
            });

            for (var row in data) {
              final id = row['id']?.toString() ?? '';
              if (!groupedData.containsKey(id)) {
                groupedData[id] = {
                  'id': row['id'],
                  'data_zaladunku': row['data_zaladunku'],
                  'dostawca': row['dostawca'],
                  'stawka_za_fracht_euro': row['stawka_za_fracht_euro'],
                  'nr_rej_auta': row['nr_rej_auta'],
                  'uwagi': row['uwagi'],
                  'towary': <String>[],
                  'cena': <String>[],
                  'ilosc_palet': <String>[],
                  'ilosc_kg_w_op': <String>[],
                  'ilosc_opakowan': <String>[],
                  'cena_pl': <String>[],
                };
              }
              groupedData[id]?['towary']?.add(row['towar']?.toString() ?? '');
              groupedData[id]?['cena']?.add(row['cena']?.toString() ?? '');
              groupedData[id]?['cena_pl']?.add(row['cena_pl']?.toString() ?? '');
              groupedData[id]?['ilosc_palet']?.add(row['ilosc_palet']?.toString() ?? '');
              groupedData[id]?['ilosc_kg_w_op']?.add(row['ilosc_kg_w_op']?.toString() ?? '');
              groupedData[id]?['ilosc_opakowan']?.add(row['ilosc_opakowan']?.toString() ?? '');
            }

            return SizedBox(
              width: double.infinity,
              child: SingleChildScrollView(
                controller: _scrollController,
                scrollDirection: Axis.vertical,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    horizontalMargin: 0,
                    headingRowHeight: 50,
                    dataRowMaxHeight: 100,
                    columnSpacing: 0,
                    columns: columnNames.entries.map((entry) {
                      return DataColumn(
                        label: Text(entry.value),
                        headingRowAlignment: MainAxisAlignment.center,
                      );
                    }).toList(),
                    rows: groupedData.values.map((row) {
                      int index = groupedData.values.toList().indexOf(row);
                      return DataRow(
                        color: WidgetStateProperty.resolveWith<Color?>(
                          (Set<WidgetState> states) {
                            if (index % 2 == 0) {
                              return Theme.of(context).colorScheme.primary.withOpacity(0.1);
                            }
                            return null; // Default color for other rows
                          },
                        ),
                        cells: columnNames.keys.map((columnName) {
                          if (columnName == 'cena_pl') {
                            return DataCell(
                              Column(
                                children: row[columnName]?.asMap().entries.map<Widget>((entry) {
                                      int index = entry.key;
                                      String data = entry.value;
                                      String towar = row['towary']?[index] ?? '';
                                      return Expanded(
                                        child: CustomCellWidget(
                                          data: data,
                                          columnName: columnName,
                                          rowId: row['id']?.toString() ?? '',
                                          onEdit: () =>
                                              _showPriceDialog(row['id']?.toString() ?? '', towar),
                                        ),
                                      );
                                    }).toList() ??
                                    [],
                              ),
                            );
                          } else if (columnName == 'towary' ||
                              columnName == 'ilosc_palet' ||
                              columnName == 'cena' ||
                              columnName == 'ilosc_kg_w_op' ||
                              columnName == 'ilosc_opakowan') {
                            return DataCell(Column(
                              children: row[columnName]?.asMap().entries.map<Widget>((entry) {
                                    int index = entry.key;
                                    String data = entry.value;
                                    String towar = row['towary']?[index] ?? '';
                                    return Expanded(
                                      child: CustomCellWidget(
                                        data: data,
                                        columnName: columnName,
                                        rowId: row['id']?.toString() ?? '',
                                        onEdit: () => editCell(
                                            row['id']?.toString() ?? '', columnName, data,
                                            towarName: towar),
                                      ),
                                    );
                                  }).toList() ??
                                  [],
                            ));
                          } else {
                            return buildCustomCellWidget(row, columnName);
                          }
                        }).toList(),
                      );
                    }).toList(),
                  ),
                ),
              ),
            );
          }
        },
      ),
    );
  }
}
