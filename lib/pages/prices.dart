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
    fetchTrucksData();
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
    if (trucksData.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    return Scaffold(
      body: SizedBox(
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
              rows: trucksData.values.map((row) {
                int index = trucksData.values.toList().indexOf(row);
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
                            String towar = row['towar']?[index] ?? '';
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
                    } else if (columnName == 'towar' ||
                        columnName == 'ilosc_palet' ||
                        columnName == 'cena' ||
                        columnName == 'ilosc_kg_w_op' ||
                        columnName == 'ilosc_opakowan') {
                      return DataCell(Column(
                        children: row[columnName]?.asMap().entries.map<Widget>((entry) {
                          int index = entry.key;
                          String data = entry.value;
                          String towar = row['towar']?[index] ?? '';
                          return Expanded(
                            child: CustomCellWidget(
                              data: data,
                              columnName: columnName,
                              rowId: row['id']?.toString() ?? '',
                              onEdit: () => editCell(
                                  row, columnName, data,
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
      ),
    );
  }
}
