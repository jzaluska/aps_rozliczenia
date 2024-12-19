import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mysql1/mysql1.dart';
import 'package:flutter/services.dart';

import 'add_truck.dart';

class CustomCellWidget extends StatefulWidget {
  final String data;
  final String columnName;
  final String rowId;
  final VoidCallback onEdit;

  const CustomCellWidget({required this.data, required this.columnName, required this.rowId, required this.onEdit, super.key});

  @override
  _CustomCellWidgetState createState() => _CustomCellWidgetState();
}

class _CustomCellWidgetState extends State<CustomCellWidget> {
  bool _isHovered = false;
  bool _isClicked = false;
  bool? _isChecked;

  @override
  void initState() {
    super.initState();
    if (widget.columnName == 'dok' || widget.columnName == 'sad' || widget.columnName == 'zc_299_291') {
      _isChecked = widget.data == '1';
    }
  }

  @override
  Widget build(BuildContext context) {
    String displayData = '';

    try {
      DateTime date = DateTime.parse(widget.data);
      displayData = DateFormat('dd-MM-yyyy').format(date);
    } catch (e) {
      displayData = widget.data;
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: () {
          if (widget.columnName != 'id' && widget.columnName != 'dok' && widget.columnName != 'sad' && widget.columnName != 'zc_299_291') {
            Clipboard.setData(ClipboardData(text: displayData));
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Skopiowano: $displayData'), duration: const Duration(seconds: 1)),
            );
          }
        },
        onTapDown: (_) => setState(() => _isClicked = true),
        onTapUp: (_) => setState(() => _isClicked = false),
        child: Stack(
          children: [
            if (widget.columnName == 'dok' || widget.columnName == 'sad' || widget.columnName == 'zc_299_291')
              Align(
                alignment: Alignment.center,
                child: Checkbox(
                  value: _isChecked,
                  onChanged: (bool? value) {
                    setState(() {
                      _isChecked = value;
                    });
                    widget.onEdit();
                  },
                ),
              )
            else
              Container(
                width: widget.columnName == 'uwagi' ? 400 : null,
                decoration: _isHovered
                    ? BoxDecoration(
                  color: _isClicked ? Colors.grey.shade300 : (_isHovered ? Colors.grey.shade200 : null),
                  borderRadius: BorderRadius.circular(16),
                )
                    : null,
                margin: const EdgeInsets.all(3),
                padding: const EdgeInsets.symmetric(horizontal: 35),
                child: Align(
                  alignment: Alignment.center,
                  child: Text(displayData, textAlign: TextAlign.center, softWrap: true,),
                ),
              ),
            if (_isHovered && widget.columnName != 'dok' && widget.columnName != 'sad' && widget.columnName != 'zc_299_291')
              Align(
                alignment: Alignment.centerRight,
                child: Container(
                  margin: const EdgeInsets.all(8),
                  height: 35,
                  width: 35,
                  child: IconButton(
                    iconSize: 20,
                    icon: const Icon(Icons.edit),
                    onPressed: widget.onEdit,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class Trucks extends StatefulWidget {
  const Trucks({super.key});

  @override
  _TrucksState createState() => _TrucksState();
}

class _TrucksState extends State<Trucks> {
  late Future<List<Map<String, dynamic>>> _trucksData;

  @override
  void initState() {
    super.initState();
    _trucksData = fetchTrucksData();
  }

  Future<List<Map<String, dynamic>>> fetchTrucksData() async {
    final settings = ConnectionSettings(
      host: '192.168.1.125',
      port: 3306,
      user: 'flutter_user',
      db: 'program',
      characterSet: CharacterSet.UTF8MB4,
    );

    final conn = await MySqlConnection.connect(settings);
    final results = await conn.query('''
    SELECT t.*, g.id AS goods_id, g.towar, g.cena, g.ilosc_palet
    FROM trucks t
    LEFT JOIN goods g ON t.id = g.truck_id
    ORDER BY t.id, g.id
    ''');
    await conn.close();

    return results.map((row) => row.fields).toList();
  }

  void _editCell(String rowId, String columnName, String data, {String? towarName}) async {
    if (columnName == 'dok' || columnName == 'sad' || columnName == 'zc_299_291') {
      bool newValue = data == '1' ? false : true;
      await _updateDatabase(rowId, columnName, newValue ? '1' : '0');
      setState(() {
        _trucksData = fetchTrucksData();
      });
    } else if (columnName == 'data_zaladunku' || columnName == 'data_rozladunku') {
      DateTime initialDate = DateTime.tryParse(data) ?? DateTime.now();
      DateTime? picked = await showDatePicker(
        context: context,
        initialDate: initialDate,
        firstDate: DateTime(2000),
        lastDate: DateTime(2101),
      );
      if (picked != null && picked != initialDate) {
        String newData = DateFormat('yyyy-MM-dd').format(picked);
        await _updateDatabase(rowId, columnName, newData);
        setState(() {
          _trucksData = fetchTrucksData();
        });
      }
    } else {
      TextEditingController controller = TextEditingController(text: data);
      String? newData = await showDialog<String>(
        context: context,
        builder: (BuildContext context) {
          return AlertDialog(
            title: const Text('Edytuj'),
            content: TextField(
              controller: controller,
              decoration: const InputDecoration(hintText: 'Edytuj dane'),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(context, null),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, controller.text),
                child: const Text('Save'),
              ),
            ],
          );
        },
      );

      if (newData != null && newData != data) {
        await _updateDatabase(rowId, columnName, newData, towarName: towarName);
        setState(() {
          _trucksData = fetchTrucksData();
        });
      }
    }
  }

  Future<void> _updateDatabase(String rowId, String columnName, String newData, {String? towarName}) async {
    final settings = ConnectionSettings(
      host: '192.168.1.125',
      port: 3306,
      user: 'flutter_user',
      db: 'program',
      characterSet: CharacterSet.UTF8MB4,
    );

    final conn = await MySqlConnection.connect(settings);
    if (columnName == 'towar' || columnName == 'cena' || columnName == 'ilosc_palet') {
      await conn.query(
        'UPDATE goods SET $columnName = ? WHERE truck_id = ? AND towar = ?',
        [newData, rowId, towarName],
      );
    } else {
      await conn.query(
        'UPDATE trucks SET $columnName = ? WHERE id = ?',
        [newData, rowId],
      );
    }
    await conn.close();
  }

  Future<void> _deleteRow(String rowId) async {
    final settings = ConnectionSettings(
      host: '192.168.1.125',
      port: 3306,
      user: 'flutter_user',
      db: 'program',
      characterSet: CharacterSet.UTF8MB4,
    );

    final conn = await MySqlConnection.connect(settings);

    // Delete all towary associated with the truck
    await conn.query('DELETE FROM goods WHERE truck_id = ?', [rowId]);

    // Delete the truck
    await conn.query('DELETE FROM trucks WHERE id = ?', [rowId]);

    await conn.close();

    setState(() {
      _trucksData = fetchTrucksData();
    });
  }

  DataCell buildCustomCellWidget(Map<String, dynamic> row, String columnName, {String? towarName}) {
    String data = row[columnName]?.toString() ?? '';

    return DataCell(CustomCellWidget(
      data: data,
      columnName: columnName,
      rowId: row['id']?.toString() ?? '',
      onEdit: () => _editCell(row['id']?.toString() ?? '', columnName, data, towarName: towarName),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _trucksData,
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

            return SingleChildScrollView(
              scrollDirection: Axis.vertical,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowHeight: 50,
                  dataRowMaxHeight: 100,
                  columnSpacing: 0,
                  columns: const [
                    DataColumn(label: Text(' ID '), headingRowAlignment: MainAxisAlignment.start),
                    DataColumn(label: Text(' Data Załadunku  '), headingRowAlignment: MainAxisAlignment.center),
                    DataColumn(label: Text(' Dostawca '), headingRowAlignment: MainAxisAlignment.center),
                    DataColumn(label: Text(' Firma Transportowa '), headingRowAlignment: MainAxisAlignment.center),
                    DataColumn(label: Text(' Transport [€] '), headingRowAlignment: MainAxisAlignment.center),
                    DataColumn(label: Text(' Nr Rej Auta '), headingRowAlignment: MainAxisAlignment.center),
                    DataColumn(label: Text(' FV Transport '), headingRowAlignment: MainAxisAlignment.center),
                    DataColumn(label: Text(' Data Rozładunku '), headingRowAlignment: MainAxisAlignment.center),
                    DataColumn(label: Text(' Agencja Celna '), headingRowAlignment: MainAxisAlignment.center),
                    DataColumn(label: Text(' Dok '), headingRowAlignment: MainAxisAlignment.center),
                    DataColumn(label: Text(' FV Agencja '), headingRowAlignment: MainAxisAlignment.center),
                    DataColumn(label: Text(' SAD '), headingRowAlignment: MainAxisAlignment.center),
                    DataColumn(label: Text(' ZC 299/291 '), headingRowAlignment: MainAxisAlignment.center),
                    DataColumn(label: Text(' Uwagi '), headingRowAlignment: MainAxisAlignment.center),
                    DataColumn(label: Text(' Towary '), headingRowAlignment: MainAxisAlignment.center),
                    DataColumn(label: Text(' Ilość Palet '), headingRowAlignment: MainAxisAlignment.center),
                    DataColumn(label: Text(' Ceny '), headingRowAlignment: MainAxisAlignment.center),
                    DataColumn(label: Text(' Usuń '), headingRowAlignment: MainAxisAlignment.center),
                  ],
                  rows: groupedData.values.map((row) {
                    return DataRow(
                      cells: [
                        DataCell(Text(row['id']?.toString() ?? '')),
                        buildCustomCellWidget(row, 'data_zaladunku'),
                        buildCustomCellWidget(row, 'dostawca'),
                        buildCustomCellWidget(row, 'firma_transportowa'),
                        buildCustomCellWidget(row, 'stawka_za_fracht_euro'),
                        buildCustomCellWidget(row, 'nr_rej_auta'),
                        buildCustomCellWidget(row, 'fv_za_transport'),
                        buildCustomCellWidget(row, 'data_rozladunku'),
                        buildCustomCellWidget(row, 'agencja_celna'),
                        buildCustomCellWidget(row, 'dok'),
                        buildCustomCellWidget(row, 'fv_od_agencji'),
                        buildCustomCellWidget(row, 'sad'),
                        buildCustomCellWidget(row, 'zc_299_291'),
                        buildCustomCellWidget(row, 'uwagi'),
                        DataCell(Column(
                          children: row['towary']?.map<Widget>((towar) {
                            return Expanded(
                              child: CustomCellWidget(
                                data: towar,
                                columnName: 'towar',
                                rowId: row['id']?.toString() ?? '',
                                onEdit: () => _editCell(row['id']?.toString() ?? '', 'towar', towar, towarName: towar),
                              ),
                            );
                          }).toList() ?? [],
                        )),
                        DataCell(Column(
                          children: row['ilosc_palet']?.asMap().entries.map<Widget>((entry) {
                            int index = entry.key;
                            String iloscPalet = entry.value;
                            String towar = row['towary']?[index] ?? '';
                            return Expanded(
                              child: CustomCellWidget(
                                data: iloscPalet,
                                columnName: 'ilosc_palet',
                                rowId: row['id']?.toString() ?? '',
                                onEdit: () => _editCell(row['id']?.toString() ?? '', 'ilosc_palet', iloscPalet, towarName: towar),
                              ),
                            );
                          }).toList() ?? [],
                        )),
                        DataCell(Column(
                          children: row['ceny']?.asMap().entries.map<Widget>((entry) {
                            int index = entry.key;
                            String cena = entry.value;
                            String towar = row['towary']?[index] ?? '';
                            return Expanded(
                              child: CustomCellWidget(
                                data: cena,
                                columnName: 'cena',
                                rowId: row['id']?.toString() ?? '',
                                onEdit: () => _editCell(row['id']?.toString() ?? '', 'cena', cena, towarName: towar),
                              ),
                            );
                          }).toList() ?? [],
                        )),
                        DataCell(
                          IconButton(
                            icon: const Icon(Icons.delete),
                            onPressed: () => _deleteRow(row['id']?.toString() ?? ''),
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
              ),
            );
          }
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          showDialog(context: context, builder: (context) => const AddTruckDialog()).then(
                  (value) => setState(() {
                _trucksData = fetchTrucksData();
              })
          );
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}