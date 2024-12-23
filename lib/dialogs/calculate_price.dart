import 'package:flutter/material.dart';

class CalculatePriceDialog extends StatefulWidget {
  final String rowId;
  final String towar;

  const CalculatePriceDialog({required this.rowId, required this.towar, Key? key}) : super(key: key);

  @override
  _CalculatePriceDialogState createState() => _CalculatePriceDialogState();
}

class _CalculatePriceDialogState extends State<CalculatePriceDialog> {
  final TextEditingController _iloscPaletController = TextEditingController();
  final TextEditingController _cenaController = TextEditingController();
  final TextEditingController _kgWOpakowaniuController = TextEditingController();
  final TextEditingController _iloscOpakowanController = TextEditingController();
  final TextEditingController _kgWAucieController = TextEditingController();
  final TextEditingController _kursEurController = TextEditingController();
  final TextEditingController _stawkaZaFrachtEuroController = TextEditingController();
  bool _czyKg = false;
  double _cenaPl = 0.0;

  void _calculateCenaPl() {
    final iloscPalet = double.tryParse(_iloscPaletController.text) ?? 0.0;
    final cena = double.tryParse(_cenaController.text) ?? 0.0;
    final kgWOpakowaniu = double.tryParse(_kgWOpakowaniuController.text) ?? 0.0;
    final iloscOpakowan = double.tryParse(_iloscOpakowanController.text) ?? 0.0;
    final kgWAucie = double.tryParse(_kgWAucieController.text) ?? 0.0;
    final kursEur = double.tryParse(_kursEurController.text) ?? 0.0;
    final stawkaZaFrachtEuro = double.tryParse(_stawkaZaFrachtEuroController.text) ?? 0.0;

    setState(() {
      _cenaPl = (iloscPalet * cena * kgWOpakowaniu * iloscOpakowan * (_czyKg ? 1 : 0) * kgWAucie * kursEur * stawkaZaFrachtEuro);
    });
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
            ),
            TextField(
              controller: _cenaController,
              decoration: const InputDecoration(labelText: 'Cena'),
              keyboardType: TextInputType.number,
            ),
            TextField(
              controller: _kgWOpakowaniuController,
              decoration: const InputDecoration(labelText: 'KG w Opakowaniu'),
              keyboardType: TextInputType.number,
            ),
            TextField(
              controller: _iloscOpakowanController,
              decoration: const InputDecoration(labelText: 'Ilość Opakowań'),
              keyboardType: TextInputType.number,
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
            ),
            TextField(
              controller: _kursEurController,
              decoration: const InputDecoration(labelText: 'Kurs EUR'),
              keyboardType: TextInputType.number,
            ),
            TextField(
              controller: _stawkaZaFrachtEuroController,
              decoration: const InputDecoration(labelText: 'Transport [€]'),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 20),
            Text('Cena PL: $_cenaPl'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            _calculateCenaPl();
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