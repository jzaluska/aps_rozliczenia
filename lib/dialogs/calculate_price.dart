import 'package:flutter/material.dart';

import '../helpers/truck_operations.dart';

class CalculatePriceDialog extends StatefulWidget {
  final dynamic row;
  final String towar;

  const CalculatePriceDialog({required this.row, required this.towar, super.key});

  @override
  _CalculatePriceDialogState createState() => _CalculatePriceDialogState();
}

class _CalculatePriceDialogState extends State<CalculatePriceDialog> with TruckOperations<CalculatePriceDialog>{
  final TextEditingController _iloscPaletController = TextEditingController();
  final TextEditingController _cenaController = TextEditingController();
  final TextEditingController _kgWOpakowaniuController = TextEditingController();
  final TextEditingController _iloscOpakowanController = TextEditingController();
  final TextEditingController _kgWAucieController = TextEditingController();
  final TextEditingController _kursEurController = TextEditingController();
  final TextEditingController _stawkaZaFrachtEuroController = TextEditingController();
  bool _czyKg = true;
  double _cenaPl = 0.0;

  dynamic row;
  late int towarIndex, towarCount;

  @override
  void initState() {
    super.initState();
    setState(() {
      row = widget.row;
      towarIndex = row['towar'].indexOf(widget.towar);
      towarCount = row['towar'].length;
      _iloscPaletController.text = row['ilosc_palet'][towarIndex];
      _cenaController.text = row['cena'][towarIndex];
      _kgWOpakowaniuController.text = row['ilosc_kg_w_op'][towarIndex];
      _iloscOpakowanController.text = row['ilosc_opakowan'][towarIndex];
      _kgWAucieController.text = row['ilosc_kg_auto'].toString() ?? '';
      _kursEurController.text = row['kurs_eur'].toString() ?? '';
      _stawkaZaFrachtEuroController.text = row['stawka_za_fracht_euro'].toString() ?? '';
      _czyKg = row['czy_kg'] == 1;
      _cenaPl = double.tryParse(row['cena_pl'][towarIndex]) ?? 0.0;
    });
  }

  Future<void> _calculateCenaPl() async {
    final iloscPalet = double.tryParse(_iloscPaletController.text) ?? 0.0;
    final cena = double.tryParse(_cenaController.text) ?? 0.0;
    final kgWOpakowaniu = double.tryParse(_kgWOpakowaniuController.text) ?? 0.0;
    final iloscOpakowan = double.tryParse(_iloscOpakowanController.text) ?? 0.0;
    final kgWAucie = double.tryParse(_kgWAucieController.text) ?? 0.0;
    final kursEur = double.tryParse(_kursEurController.text) ?? 0.0;
    final stawkaZaFrachtEuro = double.tryParse(_stawkaZaFrachtEuroController.text) ?? 0.0;

    if(_czyKg) {
      _cenaPl = (cena + (stawkaZaFrachtEuro / kgWAucie)) * 1.05 * kursEur;
      setState(() {
        _cenaPl = double.parse(_cenaPl.toStringAsFixed(2));
      });
    } else {
      int iloscPaletAuto = 0;
      for (String x in row['ilosc_palet']) {
        iloscPaletAuto += int.parse(x);
      }
      final kgTowaru = kgWOpakowaniu * iloscOpakowan;
      final frachtPalety = stawkaZaFrachtEuro / iloscPaletAuto * iloscPalet;
      _cenaPl = (cena + (frachtPalety / kgTowaru)) * 1.05 * kursEur;
      setState(() {
        _cenaPl = double.parse(_cenaPl.toStringAsFixed(2));
      });
    }

    // Update the database with the new values
    await updateDatabase(row['id'], 'cena_pl', _cenaPl.toString(), towarName: widget.towar);
    await updateDatabase(row['id'], 'ilosc_palet', _iloscPaletController.text, towarName: widget.towar);
    await updateDatabase(row['id'], 'cena', _cenaController.text, towarName: widget.towar);
    await updateDatabase(row['id'], 'ilosc_kg_w_op', _kgWOpakowaniuController.text, towarName: widget.towar);
    await updateDatabase(row['id'], 'ilosc_opakowan', _iloscOpakowanController.text, towarName: widget.towar);
    await updateDatabase(row['id'], 'ilosc_kg_auto', _kgWAucieController.text);
    await updateDatabase(row['id'], 'kurs_eur', _kursEurController.text);
    await updateDatabase(row['id'], 'stawka_za_fracht_euro', _stawkaZaFrachtEuroController.text);
    await updateDatabase(row['id'], 'czy_kg', _czyKg ? '1' : '0');
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Calculate Cena PL for ${widget.towar}'),
      content: SingleChildScrollView(
        child: Column(
          children: [
            TextField(
              controller: _iloscPaletController,
              decoration: const InputDecoration(labelText: 'Ilość Palet'),
              keyboardType: TextInputType.number,
              inputFormatters: [NumberInputFormatter()],
            ),
            TextField(
              controller: _cenaController,
              decoration: const InputDecoration(labelText: 'Cena'),
              keyboardType: TextInputType.number,
              inputFormatters: [NumberInputFormatter()],
            ),
            TextField(
              controller: _kgWOpakowaniuController,
              decoration: const InputDecoration(labelText: 'KG w Opakowaniu'),
              keyboardType: TextInputType.number,
              inputFormatters: [NumberInputFormatter()],
            ),
            TextField(
              controller: _iloscOpakowanController,
              decoration: const InputDecoration(labelText: 'Ilość Opakowań'),
              keyboardType: TextInputType.number,
              inputFormatters: [NumberInputFormatter()],
            ),
            Row(
              children: [
                const Padding(
                  padding: EdgeInsets.only(right: 8.0),
                  child: Text('Na KG?', style: TextStyle(fontSize: 16)),
                ),
                Checkbox(
                  value: _czyKg,
                  onChanged: (bool? value) {
                    setState(() {
                      _czyKg = value ?? false;
                    });
                  },
                ),
              ],
            ),
            TextField(
              controller: _kgWAucieController,
              decoration: const InputDecoration(labelText: 'KG w aucie'),
              keyboardType: TextInputType.number,
              inputFormatters: [NumberInputFormatter()],
            ),
            TextField(
              controller: _kursEurController,
              decoration: const InputDecoration(labelText: 'Kurs EUR'),
              keyboardType: TextInputType.number,
              inputFormatters: [NumberInputFormatter()],
            ),
            TextField(
              controller: _stawkaZaFrachtEuroController,
              decoration: const InputDecoration(labelText: 'Transport [€]'),
              keyboardType: TextInputType.number,
              inputFormatters: [NumberInputFormatter()],
            ),
            const SizedBox(height: 20),
            Text('Cena PL: $_cenaPl', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            _calculateCenaPl();
            //     .then((_) {
            //   Navigator.of(context).pop();
            // });
          },
          child: const Text('Oblicz'),
        ),
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: const Text('Anuluj'),
        ),
      ],
    );
  }
}