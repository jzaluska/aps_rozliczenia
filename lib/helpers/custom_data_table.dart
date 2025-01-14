import 'package:data_table_2/data_table_2.dart';
import '../dialogs/add_truck.dart';
import '../dialogs/calculate_price.dart';
import '../helpers/truck_operations.dart';
import 'package:flutter/material.dart';

import 'custom_cell.dart';

class CustomDataTable extends StatefulWidget {
  const CustomDataTable({
    super.key,
    required this.columnNames,
  });

  final Map<String, String> columnNames;

  @override
  _CustomDataTableState createState() => _CustomDataTableState();
}

class _CustomDataTableState extends State<CustomDataTable> with TruckOperations<CustomDataTable> {
  double _minWidth = 1300;

  List<String> smallColumns = [
    'id',
    'cena',
    'usun',
    'edytuj_towary',
    'ilosc_palet',
    'ilosc_kg_w_op'
        'ilosc_opakowan',
    'ilosc_kg_auto',
    'kurs_eur',
    'cena_pl'
  ];

  @override
  void initState() {
    super.initState();
    fetchTrucksData();
  }

  @override
  Widget build(BuildContext context) {
    if (trucksData.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    return Scaffold(
      body: DataTable2(
        minWidth: _minWidth,
        isHorizontalScrollBarVisible: true,
        fixedTopRows: 1,
        horizontalMargin: 0,
        bottomMargin: 75,
        headingRowHeight: 50,
        dataRowHeight: 80,
        columnSpacing: 0,
        dataTextStyle: const TextStyle(fontSize: 12, color: Colors.black),
        headingTextStyle:
            const TextStyle(fontSize: 12, color: Colors.black, fontWeight: FontWeight.bold),
        headingRowColor: WidgetStateProperty.resolveWith<Color?>(
          (Set<WidgetState> states) {
            return Theme.of(context).colorScheme.primary.withValues(alpha: 0.25);
          },
        ),
        columns: widget.columnNames.entries.map((entry) {
          return DataColumn2(
            label: Text(entry.value),
            size: entry.key == 'uwagi'
                ? ColumnSize.L
                : (boolColumns.contains(entry.key) || smallColumns.contains(entry.key)
                    ? ColumnSize.S
                    : ColumnSize.M),
            headingRowAlignment: MainAxisAlignment.center,
          );
        }).toList(),
        rows: trucksData.values.map((row) {
          int index = trucksData.values.toList().indexOf(row);
          return DataRow2(
            color: WidgetStateProperty.resolveWith<Color?>(
              (Set<WidgetState> states) {
                if (index % 2 != 0) {
                  return Theme.of(context).colorScheme.primary.withValues(alpha: 0.1);
                }
                return null; // Default color for other rows
              },
            ),
            cells: widget.columnNames.keys.map((columnName) {
              if (columnName == 'usun') {
                return DataCell(
                  Center(
                    child: IconButton(
                      icon: const Icon(Icons.delete),
                      onPressed: () => deleteRow(row['id']?.toString() ?? ''),
                    ),
                  ),
                );
              } else if (columnName == 'edytuj_towary') {
                return DataCell(
                  Center(
                    child: IconButton(
                      icon: const Icon(Icons.edit_note),
                      onPressed: () => editGoods(row['id']?.toString() ?? ''),
                    ),
                  ),
                );
              } else if (columnName == 'cena_pl') {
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
                              onEdit: () => _showPriceDialog(row['id']?.toString() ?? '', towar),
                            ),
                          );
                        }).toList() ??
                        [],
                  ),
                );
              } else if (goodsColumns.contains(columnName)) {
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
                            onEdit: () => editCell(row, columnName, data, towarName: towar),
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
      persistentFooterButtons: [
        Row(
          children: [
            const SizedBox(width: 10),
            IconButton(
              onPressed: () {
                // Your onPressed function here
              },
              icon: const Icon(Icons.edit_note),
              iconSize: 30,
              tooltip: 'Edytuj towary',
            ),
            const SizedBox(width: 10),
            IconButton(
              onPressed: () {
                // Your onPressed function here
              },
              icon: const Icon(Icons.delete),
              iconSize: 30,
              tooltip: 'Usuń',
            ),
            const Spacer(),
            TextButton(
              onPressed: () {
                fetchTrucksData();
              },
              child: const Text('Odśwież'),
            ),
            Slider(
              value: _minWidth,
              min: 1300,
              max: 2800,
              divisions: 15,
              label: _minWidth.round().toString(),
              onChanged: (double value) {
                setState(() {
                  _minWidth = value;
                });
              },
            ),
            FloatingActionButton.extended(
              onPressed: () {
                showDialog(context: context, builder: (context) => const AddTruckDialog())
                    .then((value) => setState(() {
                          setState(() {
                            fetchTrucksData();
                          });
                        }));
              },
              label: const Text('Dodaj auto'),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ],
    );
  }

  void _showPriceDialog(String rowId, String towar) {
    showDialog(
      context: context,
      builder: (context) {
        return CalculatePriceDialog(rowId: rowId, towar: towar);
      },
    );
  }
}
