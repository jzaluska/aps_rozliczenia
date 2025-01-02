import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:intl/intl.dart';
import 'package:mysql1/mysql1.dart';
import 'package:flutter/material.dart';

import 'custom_cell.dart';

mixin TruckOperations<T extends StatefulWidget> on State<T> {
  late Map<String, Map<String, dynamic>> trucksData = {};

  final List<String> boolColumns = ['dok', 'sad', 'zc_299_291', 'czy_kg'];
  final List<String> goodsColumns = [
    'towar',
    'cena',
    'ilosc_palet',
    'ilosc_kg_w_op',
    'ilosc_opakowan',
    'cena_pl'
  ];

  final connectionSettings = ConnectionSettings(
    host: dotenv.env['DB_HOST']!,
    port: int.parse(dotenv.env['DB_PORT']!),
    user: dotenv.env['DB_USER']!,
    password: dotenv.env['DB_PASSWORD']!,
    db: dotenv.env['DB_NAME']!,
    characterSet: CharacterSet.UTF8MB4,
  );

  DataCell buildCustomCellWidget(Map<String, dynamic> row, String columnName, {String? towarName}) {
    String data = row[columnName]?.toString() ?? '';

    return DataCell(CustomCellWidget(
      data: data,
      columnName: columnName,
      rowId: row['id']!,
      onEdit: () => editCell(row, columnName, data, towarName: towarName),
    ));
  }

  Future<void> fetchTrucksData() async {
    final conn = await MySqlConnection.connect(connectionSettings);

    final results = await conn.query('''
    SELECT t.*, g.towar, g.cena, g.ilosc_palet, g.ilosc_kg_w_op, g.ilosc_opakowan, g.cena_pl
    FROM trucks t
    LEFT JOIN goods g ON t.id = g.truck_id
    ORDER BY t.id, g.id
    ''');

    final Map<String, Map<String, dynamic>> trucks = {};

    for (var row in results) {
      final id = row['id']!;
      if (!trucks.containsKey(id)) {
        trucks[id] = {
          'id': id,
          'data_zaladunku': row['data_zaladunku'],
          'data_rozladunku': row['data_rozladunku'],
          'dok': row['dok'] ?? '0',
          'sad': row['sad'] ?? '0',
          'zc_299_291': row['zc_299_291'] ?? '0',
          'czy_kg': row['czy_kg'] ?? '0',
          'towar': <String>[],
          'cena': <String>[],
          'ilosc_palet': <String>[],
          'ilosc_kg_w_op': <String>[],
          'ilosc_opakowan': <String>[],
          'cena_pl': <String>[],
          'dostawca': row['dostawca'] ?? '',
          'stawka_za_fracht_euro': row['stawka_za_fracht_euro'] ?? '',
          'nr_rej_auta': row['nr_rej_auta'] ?? '',
          'uwagi': row['uwagi'] ?? '',
          'firma_transportowa': row['firma_transportowa'] ?? '',
          'fv_za_transport': row['fv_za_transport'] ?? '',
          'agencja_celna': row['agencja_celna'] ?? '',
          'fv_od_agencji': row['fv_od_agencji'] ?? '',
        };
      }
      for(String columnName in goodsColumns) { // Add each goods column to the corresponding list
        trucks[id]?[columnName]?.add(row[columnName]?.toString() ?? '');
      }
    }

    await conn.close();

    setState(() {
      trucksData = trucks;
    });
  }

  void editCell(Map<String, dynamic> row, String columnName, String data,
      {String? towarName}) async {
    String rowId = row['id'];
    String? newData;
    if (boolColumns.contains(columnName)) {
      newData = data == '1' ? '0' : '1';
    } else if (columnName == 'data_zaladunku' || columnName == 'data_rozladunku') {
      DateTime initialDate = DateTime.tryParse(data) ?? DateTime.now();
      DateTime? picked = await showDatePicker(
        context: context,
        initialDate: initialDate,
        firstDate: DateTime(2000),
        lastDate: DateTime(2101),
      );
      if (picked != null && picked != initialDate) {
        newData = DateFormat('yyyy-MM-dd').format(picked);
      }
    } else {
      TextEditingController controller = TextEditingController(text: data);
      newData = await showDialog<String>(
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
                child: const Text('Anuluj'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, controller.text),
                child: const Text('Zapisz'),
              ),
            ],
          );
        },
      );
    }

    if (newData != null && newData != data) {
      await _updateDatabase(rowId, columnName, newData, towarName: towarName).then((_) {
        setState(() {
          if (towarName != null) {
            trucksData[rowId]?[columnName]?[trucksData[rowId]?[columnName]?.indexOf(data)] =
                newData;
          } else {
            trucksData[rowId]?[columnName] = newData;
          }
        });
      });
    }
  }

  Future<void> editGoods(String rowId) async {
    Map<String, List<String>> goodsData = {};
    for (String columnName in goodsColumns) {
      goodsData[columnName] = trucksData[rowId]?[columnName] ?? [];
    }

    await showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            return AlertDialog(
              title: const Text('Edytuj towary'),
              content: SingleChildScrollView(
                child: Column(
                  children: [
                    for (int i = 0; i < goodsData['towar']!.length; i++)
                      Row(
                        children: [
                          Expanded(
                            child: Text(goodsData['towar']![i]),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete, color: Colors.red),
                            onPressed: () {
                              setState(() {
                                for (String columnName in goodsColumns) {
                                  trucksData[rowId]![columnName]!.removeAt(i);
                                }
                              });
                            },
                          ),
                        ],
                      ),
                    const SizedBox(height: 20),
                    ElevatedButton.icon(
                      onPressed: () async {
                        String? newTowar = await showDialog<String>(
                          context: context,
                          builder: (BuildContext context) {
                            TextEditingController controller = TextEditingController();
                            return AlertDialog(
                              title: const Text('Dodaj towar'),
                              content: TextField(
                                controller: controller,
                                decoration: const InputDecoration(hintText: 'Nazwa towaru'),
                              ),
                              actions: <Widget>[
                                TextButton(
                                  onPressed: () => Navigator.pop(context, null),
                                  child: const Text('Anuluj'),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(context, controller.text),
                                  child: const Text('Dodaj'),
                                ),
                              ],
                            );
                          },
                        );

                        if (newTowar != null && newTowar.isNotEmpty) {
                          setState(() {
                            for (String columnName in goodsColumns) {
                              trucksData[rowId]![columnName]!.add('');
                            }
                            trucksData[rowId]!['towar']!.last = newTowar;
                          });
                        }
                      },
                      icon: const Icon(Icons.add),
                      label: const Text('Dodaj towar'),
                    ),
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Zamknij'),
                ),
                TextButton(
                  onPressed: () async {
                    // Update the database with the new goods data
                    for (int i = 0; i < goodsData['towar']!.length; i++) {
                      await _updateDatabase(rowId, 'towar', goodsData['towar']![i]);
                      // Update other columns as needed
                    }
                    Navigator.pop(context);
                  },
                  child: const Text('Zapisz'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> deleteRow(String rowId) async {
    bool? confirmDelete = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Potwierdź'),
          content: Text("Czy na pewno usunąć auto $rowId?"),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Anuluj'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Usuń', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );

    if (confirmDelete == true) {
      final conn = await MySqlConnection.connect(connectionSettings);

      // Delete all towar associated with the truck
      await conn.query('DELETE FROM goods WHERE truck_id = ?', [rowId]);

      // Delete the truck
      await conn.query('DELETE FROM trucks WHERE id = ?', [rowId]);

      await conn.close();

      setState(() {
        trucksData.remove(rowId);
      });
    }
  }

  Future<void> _updateDatabase(String rowId, String columnName, String newData,
      {String? towarName}) async {
    final conn = await MySqlConnection.connect(connectionSettings);

    if (goodsColumns.contains(columnName)) {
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
}
