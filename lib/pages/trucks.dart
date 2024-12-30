import 'package:data_table_2/data_table_2.dart';
import 'package:flutter/material.dart';
import '../dialogs/add_truck.dart';
import '../helpers/custom_cell.dart';
import '../helpers/truck_operations.dart';

class Trucks extends StatefulWidget {
  const Trucks({super.key});

  @override
  _TrucksState createState() => _TrucksState();
}

class _TrucksState extends State<Trucks> with TruckOperations<Trucks> {
  final ScrollController _scrollController = ScrollController();
  bool _isHovered = false;
  bool _isAtTop = true;

  double _minWidth = 2002;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_scrollListener);
    fetchTrucksData();
  }

  void _scrollListener() {
    if (_scrollController.position.atEdge) {
      if (_scrollController.position.pixels == 0) {
        setState(() {
          _isAtTop = true;
        });
      }
    } else {
      setState(() {
        _isAtTop = false;
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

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
    'usun': 'Usuń',
  };

  @override
  Widget build(BuildContext context) {
    if (trucksData.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    return Scaffold(
      persistentFooterButtons: [
        Row(
          children: [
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
            TextButton(
              onPressed: () {
                fetchTrucksData();
              },
              child: const Text('Odśwież'),
            ),
          ],
        )
      ],
      body: DataTable2(
        minWidth: _minWidth,
        isHorizontalScrollBarVisible: true,
        scrollController: _scrollController,
        fixedTopRows: 1,
        horizontalMargin: 0,
        bottomMargin: 10,
        headingRowHeight: 50,
        dataRowHeight: 80,
        columnSpacing: 0,
        columns: columnNames.entries.map((entry) {
          return DataColumn2(
            label: Text(entry.value),
            size: entry.key == 'uwagi'
                ? ColumnSize.L
                : (boolColumns.contains(entry.key) || entry.key == 'id'
                ? ColumnSize.S : ColumnSize.M),
            headingRowAlignment: MainAxisAlignment.center,
          );
        }).toList(),
        rows: trucksData.values.map((row) {
          int index = trucksData.values.toList().indexOf(row);
          return DataRow2(
            color: WidgetStateProperty.resolveWith<Color?>(
              (Set<WidgetState> states) {
                if (index % 2 == 0) {
                  return Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: 0.1);
                }
                return null; // Default color for other rows
              },
            ),
            cells: columnNames.keys.map((columnName) {
              if (columnName == 'usun') {
                return DataCell(
                  Center(
                    child: IconButton(
                      icon: const Icon(Icons.delete),
                      onPressed: () => deleteRow(row['id']?.toString() ?? ''),
                    ),
                  ),
                );
              } else if (goodsColumns.contains(columnName)) {
                return DataCell(Column(
                  children:
                      row[columnName]?.asMap().entries.map<Widget>((entry) {
                            int index = entry.key;
                            String data = entry.value;
                            String towar = row['towar']?[index] ?? '';
                            return Expanded(
                              child: CustomCellWidget(
                                data: data,
                                columnName: columnName,
                                rowId: row['id']?.toString() ?? '',
                                onEdit: () => editCell(row, columnName, data,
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
      floatingActionButton: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: AnimatedOpacity(
          opacity: _isHovered || _isAtTop ? 1.0 : 0.4,
          duration: const Duration(milliseconds: 300),
          child: FloatingActionButton.extended(
            onPressed: () {
              showDialog(
                      context: context,
                      builder: (context) => const AddTruckDialog())
                  .then((value) => setState(() {
                        setState(() {
                          fetchTrucksData();
                        });
                      }));
            },
            label: const Text('Dodaj auto'),
            icon: const Icon(Icons.add),
          ),
        ),
      ),
    );
  }
}
