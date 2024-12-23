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
  //late Future<List<Map<String, dynamic>>> trucksData;
  final ScrollController _scrollController = ScrollController();
  bool _isHovered = false;
  bool _isAtTop = true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_scrollListener);
    trucksData = fetchTrucksData();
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
    'towary': 'Towary',
    'ilosc_palet': 'Ilość Palet',
    'ceny': 'Ceny',
    'usun': 'Usuń',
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
                  'firma_transportowa': row['firma_transportowa'],
                  'stawka_za_fracht_euro': row['stawka_za_fracht_euro'],
                  'nr_rej_auta': row['nr_rej_auta'],
                  'fv_za_transport': row['fv_za_transport'],
                  'data_rozladunku': row['data_rozladunku'],
                  'agencja_celna': row['agencja_celna'],
                  'dok': row['dok'],
                  'fv_od_agencji': row['fv_od_agencji'],
                  'sad': row['sad'],
                  'zc_299_291': row['zc_299_291'],
                  'uwagi': row['uwagi'],
                  'towary': <String>[],
                  'ceny': <String>[],
                  'ilosc_palet': <String>[],
                };
              }
              groupedData[id]?['towary']?.add(row['towar']?.toString() ?? '');
              groupedData[id]?['ceny']?.add(row['cena']?.toString() ?? '');
              groupedData[id]?['ilosc_palet']?.add(row['ilosc_palet']?.toString() ?? '');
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
                          if (columnName == 'usun') {
                            return DataCell(
                              Container(
                                margin: const EdgeInsets.all(15),
                                child: IconButton(
                                  icon: const Icon(Icons.delete),
                                  onPressed: () => deleteRow(row['id']?.toString() ?? ''),
                                ),
                              ),
                            );
                          } else if (columnName == 'towary' ||
                              columnName == 'ilosc_palet' ||
                              columnName == 'ceny') {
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
      floatingActionButton: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: AnimatedOpacity(
          opacity: _isHovered || _isAtTop ? 1.0 : 0.4,
          duration: const Duration(milliseconds: 300),
          child: FloatingActionButton.extended(
            onPressed: () {
              showDialog(context: context, builder: (context) => const AddTruckDialog())
                  .then((value) => setState(() {
                        trucksData = fetchTrucksData();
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
