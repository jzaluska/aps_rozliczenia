import 'package:flutter/material.dart';
import 'package:mysql1/mysql1.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class ShowTruckDialog extends StatefulWidget {
  final String truckId;

  const ShowTruckDialog({super.key, required this.truckId});

  @override
  ShowTruckDialogState createState() => ShowTruckDialogState();
}

class ShowTruckDialogState extends State<ShowTruckDialog> {
  final _formKey = GlobalKey<FormState>();
  final Map<String, TextEditingController> _controllers = {
    'dostawca': TextEditingController(),
    'firma_transportowa': TextEditingController(),
    'uwagi': TextEditingController(),
    'fv_za_transport': TextEditingController(),
  };

  final connectionSettings = ConnectionSettings(
    host: dotenv.env['DB_HOST']!,
    port: int.parse(dotenv.env['DB_PORT']!),
    user: dotenv.env['DB_USER']!,
    password: dotenv.env['DB_PASSWORD']!,
    db: dotenv.env['DB_NAME']!,
    characterSet: CharacterSet.UTF8MB4,
  );

  DateTime? _dataZaladunku, _dataRozladunku;
  bool? _dok, _sad, _zc_299_291;
  final List<Map<String, String>> _towary = [];

  @override
  void initState() {
    super.initState();
    _fetchTruckData();
  }

  Future<void> _fetchTruckData() async {
    final conn = await MySqlConnection.connect(connectionSettings);

    var results = await conn.query(
      'SELECT * FROM trucks WHERE id = ?',
      [widget.truckId],
    );

    if (results.isNotEmpty) {
      var row = results.first;
      setState(() {
        _dataZaladunku = row['data_rozladunku'];
        _controllers['dostawca']!.text = (row['dostawca'] ?? '').toString();
        _controllers['firma_transportowa']!.text = (row['firma_transportowa'] ?? '').toString();
        _controllers['uwagi']!.text = (row['uwagi'] ?? '').toString();
        _dataRozladunku = row['data_rozladunku'];
        _controllers['fv_za_transport']!.text = (row['fv_za_transport'] ?? '').toString();
        _dok = row['dok'] == 1;
        _sad = row['sad'] == 1;
        _zc_299_291 = row['zc_299_291'] == 1;
      });
    }

    var goodsResults = await conn.query(
      'SELECT * FROM goods WHERE truck_id = ?',
      [widget.truckId],
    );

    setState(() {
      _towary.clear();
      for (var row in goodsResults) {
        _towary.add({
          'towar': row['towar'],
          'ilosc_palet': row['ilosc_palet'].toString(),
          'cena': row['cena'].toString(),
        });
      }
    });

    await conn.close();
  }

  Future<void> _saveChanges() async {
    final conn = await MySqlConnection.connect(connectionSettings);

    await conn.query(
      'UPDATE trucks SET data_zaladunku = ?, dostawca = ?, firma_transportowa = ?, uwagi = ?, data_rozladunku = ?, fv_za_transport = ?, dok = ?, sad = ?, zc_299_291 = ? WHERE id = ?',
      [
        _dataZaladunku?.toString(),
        _controllers['dostawca']!.text,
        _controllers['firma_transportowa']!.text,
        _controllers['uwagi']!.text,
        _dataRozladunku?.toString(),
        _controllers['fv_za_transport']!.text,
        _dok,
        _sad,
        _zc_299_291,
        widget.truckId,
      ],
    );

    await conn.close();
  }

  Future<void> _selectDate(BuildContext context, DateTime? data) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: data ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2101),
    );
    if (picked != null && picked != data) {
      setState(() {
        data = picked;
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
                Text(widget.truckId, style: Theme.of(context).textTheme.headlineLarge),
                const SizedBox(height: 20),
                for (var entry in _controllers.entries) ...[
                  TextFormField(
                    controller: entry.value,
                    decoration: InputDecoration(labelText: entry.key.replaceAll('_', ' ')),
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    Expanded(
                      child: ListTile(
                        title: const Text('Data Załadunku'),
                        subtitle: Text(_dataZaladunku == null
                            ? 'Wybierz datę'
                            : _dataZaladunku!.toLocal().toString().split(' ')[0]),
                        onTap: () => _selectDate(context, _dataZaladunku),
                      ),
                    ),
                    Expanded(
                      child: ListTile(
                        title: const Text('Data Rozładunku'),
                        subtitle: Text(_dataRozladunku == null
                            ? 'Wybierz datę'
                            : _dataRozladunku!.toLocal().toString().split(' ')[0]),
                        onTap: () => _selectDate(context, _dataRozladunku),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: CheckboxListTile(
                        contentPadding: const EdgeInsets.all(10),
                        title: const Text('Dok'),
                        value: _dok ?? false,
                        onChanged: (bool? value) {
                          setState(() {
                            _dok = value;
                          });
                        },
                      ),
                    ),
                    Expanded(
                      child: CheckboxListTile(
                        title: const Text('Sad'),
                        value: _sad ?? false,
                        onChanged: (bool? value) {
                          setState(() {
                            _sad = value;
                          });
                        },
                      ),
                    ),
                    Expanded(
                      child: CheckboxListTile(
                        title: const Text('ZC 299/291'),
                        value: _zc_299_291 ?? false,
                        onChanged: (bool? value) {
                          setState(() {
                            _zc_299_291 = value;
                          });
                        },
                      ),
                    ),
                  ],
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
                ElevatedButton(
                  onPressed: () async {
                    if (_formKey.currentState!.validate()) {
                      Navigator.pop(context);
                      await _saveChanges();
                    }
                  },
                  child: const Text('Zapisz zmiany'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
