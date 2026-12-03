import 'package:material_ui/material_ui.dart';

import '../utils/formatters.dart';
import '../widgets/expressive.dart';

/// Dialog for adding a new cargo item or editing an existing one.
class AddOrEditGoodDialog extends StatefulWidget {
  const AddOrEditGoodDialog({
    this.name = '',
    this.price = '',
    this.paletteCount = '',
    super.key,
  });

  final String name;
  final String price;
  final String paletteCount;

  @override
  State<AddOrEditGoodDialog> createState() => _AddOrEditGoodDialogState();
}

class _AddOrEditGoodDialogState extends State<AddOrEditGoodDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _priceController;
  late final TextEditingController _paletteController;

  bool get _isEdit => widget.name.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.name);
    _priceController = TextEditingController(text: widget.price);
    _paletteController = TextEditingController(text: widget.paletteCount);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    _paletteController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop<Map<String, String>>(context, {
      'towar': _nameController.text.trim(),
      'cena': _priceController.text.trim(),
      'ilosc_palet': _paletteController.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: ExpressiveDialogHeader(
        icon: _isEdit ? Icons.edit_outlined : Icons.add_box_outlined,
        title: _isEdit ? 'Edytuj towar' : 'Dodaj towar',
        subtitle: 'Wpisz nazwę, liczbę palet oraz cenę zakupu w euro',
      ),
      content: SizedBox(
        width: 400,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nameController,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Nazwa towaru *',
                  hintText: 'np. Pomidory cherry',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Podaj nazwę towaru';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _paletteController,
                      decoration: const InputDecoration(
                        labelText: 'Ilość palet',
                        suffixText: 'pal.',
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: const [NumberInputFormatter(allowDecimal: false)],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _priceController,
                      decoration: const InputDecoration(
                        labelText: 'Cena zakupu',
                        suffixText: '€',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: const [NumberInputFormatter()],
                      onFieldSubmitted: (_) => _submit(),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: const Text('Anuluj'),
        ),
        FilledButton.icon(
          onPressed: _submit,
          icon: Icon(_isEdit ? Icons.check : Icons.add),
          label: Text(_isEdit ? 'Zapisz' : 'Dodaj'),
        ),
      ],
    );
  }
}