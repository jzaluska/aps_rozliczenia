import 'package:flutter/material.dart';

class AddOrEditGoodDialog extends StatelessWidget {
  final TextEditingController nameController;
  final TextEditingController priceController;
  final TextEditingController paletteCountController;
  final bool isEdit;

  AddOrEditGoodDialog({
    String name = '',
    String price = '',
    String paletteCount = '',
    super.key,
  })  : nameController = TextEditingController(text: name),
        priceController = TextEditingController(text: price),
        paletteCountController = TextEditingController(text: paletteCount),
        isEdit = name != '';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: isEdit ? const Text('Edytuj towar') : const Text('Dodaj towar'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: nameController,
            decoration: const InputDecoration(labelText: 'Nazwa towaru'),
          ),
          TextField(
            controller: priceController,
            decoration: const InputDecoration(labelText: 'Cena'),
          ),
          TextField(
            controller: paletteCountController,
            decoration: const InputDecoration(labelText: 'Ilość palet'),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: const Text('Anuluj'),
        ),
        TextButton(
          onPressed: () {
            Navigator.pop(
              context,
              {
                'towar': nameController.text,
                'cena': priceController.text,
                'ilosc_palet': paletteCountController.text,
              },
            );
          },
          child: isEdit ? const Text('Zapisz') :  const Text('Dodaj'),
        ),
      ],
    );
  }
}