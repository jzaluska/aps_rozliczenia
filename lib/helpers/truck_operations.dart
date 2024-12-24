import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:intl/intl.dart';
import 'package:mysql1/mysql1.dart';
import 'package:flutter/material.dart';

import 'custom_cell.dart';

mixin TruckOperations<T extends StatefulWidget> on State<T> {
  late Map<String, Map<String, dynamic>> trucksData = {};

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
      rowId: row['id']?.toString() ?? '',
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
      final id = row['id']?.toString() ?? '';
      if (!trucks.containsKey(id)) {
        trucks[id] = {
          'id': id,
          'data_zaladunku': row['data_zaladunku'],
          'data_rozladunku': row['data_rozladunku'],
          'dok': row['dok'],
          'sad': row['sad'],
          'zc_299_291': row['zc_299_291'],
          'czy_kg': row['czy_kg'],
          'towar': <String>[],
          'ceny': <String>[],
          'ilosc_palet': <String>[],
          'ilosc_kg_w_op': <String>[],
          'ilosc_opakowan': <String>[],
          'cena_pl': <String>[],
          'dostawca': row['dostawca'],
          'stawka_za_fracht_euro': row['stawka_za_fracht_euro'],
          'nr_rej_auta': row['nr_rej_auta'],
          'uwagi': row['uwagi'],
          'firma_transportowa': row['firma_transportowa'],
          'fv_za_transport': row['fv_za_transport'],
          'agencja_celna': row['agencja_celna'],
          'fv_od_agencji': row['fv_od_agencji'],
        };
      }
      trucks[id]?['towar']?.add(row['towar']?.toString() ?? '');
      trucks[id]?['cena']?.add(row['cena']?.toString() ?? '');
      trucks[id]?['cena_pl']?.add(row['cena_pl']?.toString() ?? '');
      trucks[id]?['ilosc_palet']?.add(row['ilosc_palet']?.toString() ?? '');
      trucks[id]?['ilosc_kg_w_op']?.add(row['ilosc_kg_w_op']?.toString() ?? '');
      trucks[id]?['ilosc_opakowan']?.add(row['ilosc_opakowan']?.toString() ?? '');
    }

    await conn.close();

    setState(() {
      trucksData = trucks;
    });
  }

  void editCell(Map<String, dynamic> row, String columnName, String data, {String? towarName}) async {
    String rowId = row['id']?.toString() ?? '';
    if (columnName == 'dok' || columnName == 'sad' || columnName == 'zc_299_291' || columnName == 'czy_kg') {
      bool newValue = data == '1' ? false : true;
      await _updateDatabase(rowId, columnName, newValue ? '1' : '0').then((_) {
        setState(() {
          trucksData[rowId]?[columnName] = newValue ? '1' : '0';
        });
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
        await _updateDatabase(rowId, columnName, newData).then((_) {
          setState(() {
            trucksData[rowId]?[columnName] = newData;
          });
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

      if (newData != null && newData != data) {
        await _updateDatabase(rowId, columnName, newData, towarName: towarName).then((_) {
          setState(() {
            if (towarName != null) {
              trucksData[rowId]?[columnName]?[trucksData[rowId]?[columnName]?.indexOf(data)] = newData;
            } else {
              trucksData[rowId]?[columnName] = newData;
            }
          });
        });
      }
    }
  }

  Future<void> deleteRow(String rowId) async {
    final conn = await MySqlConnection.connect(connectionSettings);

    // Delete all towar associated with the truck
    await conn.query('DELETE FROM goods WHERE truck_id = ?', [rowId]);

    // Delete the truck
    await conn.query('DELETE FROM trucks WHERE id = ?', [rowId]);

    await conn.close();

    setState(() {
      fetchTrucksData();
    });
  }

  Future<void> _updateDatabase(String rowId, String columnName, String newData, {String? towarName}) async {
    final conn = await MySqlConnection.connect(connectionSettings);

    if (columnName == 'towar' || columnName == 'cena' || columnName == 'cena_pl' || columnName == 'ilosc_palet' || columnName == 'ilosc_kg_w_op' || columnName == 'ilosc_opakowan') {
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