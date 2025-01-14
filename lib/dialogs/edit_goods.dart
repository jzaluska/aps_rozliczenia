import 'package:aps_rozliczenia/dialogs/edit_goods_add_or_edit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:mysql1/mysql1.dart';

class EditGoodsDialog extends StatefulWidget {
  final Map<String, Map<String, dynamic>> trucksData;
  final List<String> goodsColumns;
  final String rowId;

  const EditGoodsDialog({
    required this.trucksData,
    required this.goodsColumns,
    required this.rowId,
    super.key,
  });

  @override
  _EditGoodsDialogState createState() => _EditGoodsDialogState();
}

class _EditGoodsDialogState extends State<EditGoodsDialog> {
  Map<String, List<String>> goodsData = {};
  List<String> editableColumns = ['towar', 'cena', 'ilosc_palet'];

  @override
  void initState() {
    super.initState();

    for (String columnName in widget.goodsColumns) {
      goodsData[columnName] = widget.trucksData[widget.rowId]?[columnName] ?? [];
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edytuj towary'),
      content: SingleChildScrollView(
        child: Column(
          children: [
            for (int i = 0; i < goodsData['towar']!.length; i++)
              Row(
                children: [
                  Expanded(
                    child: Text(
                        "${goodsData['towar']![i]} -- ${goodsData['ilosc_palet']![i]} pal -- ${goodsData['cena']![i]} eur"),
                  ),
                  const SizedBox(width: 20),
                  IconButton(
                    icon: const Icon(Icons.edit),
                    onPressed: () async {
                      Map<String, String>? editedGood = await showDialog<Map<String, String>>(
                        context: context,
                        builder: (BuildContext context) {
                          return AddOrEditGoodDialog(
                            name: goodsData['towar']![i],
                            price: goodsData['cena']![i],
                            paletteCount: goodsData['ilosc_palet']![i],
                          );
                        },
                      );

                      if (editedGood != null) {
                        setState(() {
                          goodsData.addAll({
                            'oryginalny_towar': [goodsData['towar']![i]],
                          });
                          goodsData['towar']![i] = goodsData['towar']![i];
                          for (String columnName in editableColumns) {
                            goodsData[columnName]![i] = editedGood[columnName]!;
                          }
                        });
                      }
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete, color: Colors.red),
                    onPressed: () async {
                      bool? confirmDelete = await showDialog<bool>(
                        context: context,
                        builder: (BuildContext context) {
                          return AlertDialog(
                            title: const Text('Potwierdź usuwanie'),
                            content:
                                Text('Czy usunąć ${goodsData['towar']![i]}?'),
                            actions: <Widget>[
                              TextButton(
                                onPressed: () => Navigator.pop(context, false),
                                child: const Text('Anuluj'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(context, true),
                                child: const Text('Usuń', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),),
                              ),
                            ],
                          );
                        },
                      );

                      if (confirmDelete == true) {
                        setState(() {
                          for (String columnName in widget.goodsColumns) {
                            goodsData[columnName]!.removeAt(i);
                          }
                        });
                      }
                    },
                  ),
                ],
              ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Dodaj towar'),
              onPressed: () async {
                Map<String, String>? newGood = await showDialog<Map<String, String>>(
                  context: context,
                  builder: (BuildContext context) {
                    return AddOrEditGoodDialog();
                  },
                );

                if (newGood != null && newGood['name']!.isNotEmpty) {
                  setState(() {
                    for (String columnName in widget.goodsColumns) {
                      goodsData[columnName]!.add('');
                    }
                    for (String columnName in editableColumns) {
                      goodsData[columnName]!.last = newGood[columnName]!;
                    }
                  });
                }
              },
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
            for (String towar in goodsData['towar']!) {
              int index = goodsData['towar']!.indexOf(towar);

              List<String> newValues = [];
              for (String columnName in editableColumns) {
                newValues.add(goodsData[columnName]![index]);
              }

              await updateDatabase(newValues, goodsData['oryginalny_towar']?[0]);
            }
            if (context.mounted) {
              Navigator.pop(context);
            }
          },
          child: const Text('Zapisz'),
        ),
      ],
    );
  }

  Future<void> updateDatabase(List<String> newValues, String? originalGood) async {
    final connectionSettings = ConnectionSettings(
      host: dotenv.env['DB_HOST']!,
      port: int.parse(dotenv.env['DB_PORT']!),
      user: dotenv.env['DB_USER']!,
      password: dotenv.env['DB_PASSWORD']!,
      db: dotenv.env['DB_NAME']!,
      characterSet: CharacterSet.UTF8MB4,
    );

    final conn = await MySqlConnection.connect(connectionSettings);

    String setClause = editableColumns.map((column) => '$column = ?').join(', ');
    await conn.query(
      'UPDATE goods SET $setClause WHERE truck_id = ? AND towar = ?',
      [...newValues, widget.rowId, originalGood ?? newValues[0]],
    );

    await conn.close();
  }
}
