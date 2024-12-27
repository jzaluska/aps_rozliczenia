import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mysql1/mysql1.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class AddTruckDialog extends StatefulWidget {
  const AddTruckDialog({super.key});

  @override
  AddTruckDialogState createState() => AddTruckDialogState();
}

class AddTruckDialogState extends State<AddTruckDialog> {
  final _formKey = GlobalKey<FormState>();
  final Map<String, TextEditingController> _controllers = {
    'id': TextEditingController(),
    'dostawca': TextEditingController(),
    'firma_transportowa': TextEditingController(),
    'uwagi': TextEditingController(),
  };

  DateTime? _dataZaladunku;
  final List<Map<String, String>> _towary = [];

  Future<void> _addTruck() async {
    final settings = ConnectionSettings(
      host: dotenv.env['DB_HOST']!,
      port: int.parse(dotenv.env['DB_PORT']!),
      user: dotenv.env['DB_USER']!,
      password: dotenv.env['DB_PASSWORD']!,
      db: dotenv.env['DB_NAME']!,
      characterSet: CharacterSet.UTF8MB4,
    );

    final conn = await MySqlConnection.connect(settings);

    // Insert truck data
    await conn.query(
      'INSERT INTO trucks (id, data_zaladunku, dostawca, firma_transportowa, uwagi) VALUES (?, ?, ?, ?, ?)',
      [
        _controllers['id']!.text,
        _dataZaladunku?.toIso8601String(),
        _controllers['dostawca']!.text,
        _controllers['firma_transportowa']!.text,
        _controllers['uwagi']!.text,
      ],
    );

    // Insert goods data
    for (var towar in _towary) {
      await conn.query(
        'INSERT INTO goods (truck_id, towar, cena, ilosc_palet) VALUES (?, ?, ?, ?)',
        [_controllers['id']!.text, towar['towar'], towar['cena'], towar['ilosc_palet']],
      );
    }

    await conn.close();
  }

  void _showAddTowarDialog() {
    final towarController = TextEditingController();
    final paletyController = TextEditingController();
    final cenaController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Dodaj Towar'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: towarController,
                decoration: const InputDecoration(labelText: 'Nazwa Towaru'),
              ),
              TextField(
                controller: paletyController,
                decoration: const InputDecoration(labelText: 'Ilosc Palet'),
                keyboardType: const TextInputType.numberWithOptions(),
                inputFormatters: [NumberDotInputFormatter()],
              ),
              TextField(
                controller: cenaController,
                decoration: const InputDecoration(labelText: 'Cena'),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [NumberDotInputFormatter()],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
              },
              child: const Text('Anuluj'),
            ),
            TextButton(
              onPressed: () {
                setState(() {
                  _towary.add({
                    'towar': towarController.text,
                    'ilosc_palet': paletyController.text,
                    'cena': cenaController.text,
                  });
                });
                Navigator.pop(context);
              },
              child: const Text('Dodaj'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2101),
    );
    if (picked != null && picked != DateTime.now()) {
      setState(() {
        _dataZaladunku = picked;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 500),
        padding: const EdgeInsets.all(24.0),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              children: [
                for (var entry in _controllers.entries)
                  TextFormField(
                    controller: entry.value,
                    decoration:
                        InputDecoration(labelText: entry.key.replaceAll('_', ' ').capitalize()),
                  ),
                ListTile(
                  title: const Text('Data Załadunku'),
                  subtitle: Text(_dataZaladunku == null
                      ? 'Wybierz datę'
                      : _dataZaladunku!.toLocal().toString().split(' ')[0]),
                  onTap: () => _selectDate(context),
                ),
                const SizedBox(height: 10),
                Text('Towary:', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 20),
                ListView.builder(
                  shrinkWrap: true,
                  itemCount: _towary.length,
                  itemBuilder: (context, index) {
                    return ListTile(
                      title: Text(_towary[index]['towar']!),
                      subtitle: Text(
                          '${_towary[index]['ilosc_palet']} palet | Cena: ${_towary[index]['cena']}'),
                    );
                  },
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  mainAxisSize: MainAxisSize.max,
                  children: [
                    ElevatedButton(
                      onPressed: _showAddTowarDialog,
                      child: const Text('Dodaj Towar'),
                    ),
                    ElevatedButton(
                      onPressed: () async {
                        if (_formKey.currentState!.validate()) {
                          await _addTruck();
                          if(context.mounted) {
                            Navigator.pop(context);
                          }
                        }
                      },
                      child: const Text('Dodaj Auto'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class NumberDotInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    String newText = newValue.text.replaceAll(',', '.');
    if (RegExp(r'^[0-9.]*$').hasMatch(newText)) {
      return newValue.copyWith(text: newText);
    }
    return oldValue;
  }
}

extension StringExtension on String {
  String capitalize() {
    return "${this[0].toUpperCase()}${substring(1)}";
  }
}
