import 'package:material_ui/material_ui.dart';

import '../services/symfonia_pz_service.dart';
import '../widgets/expressive.dart';

/// Dialog for configuring local Symfonia ODBC DSN / credentials (read-only).
class SymfoniaConfigDialog extends StatefulWidget {
  const SymfoniaConfigDialog({super.key, required this.initial});

  final SymfoniaOdbcConfig initial;

  @override
  State<SymfoniaConfigDialog> createState() => _SymfoniaConfigDialogState();
}

class _SymfoniaConfigDialogState extends State<SymfoniaConfigDialog> {
  late final TextEditingController _dsnCtrl;
  late final TextEditingController _userCtrl;
  late final TextEditingController _passCtrl;
  late final TextEditingController _driverCtrl;
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    _dsnCtrl = TextEditingController(text: widget.initial.dsn);
    _userCtrl = TextEditingController(text: widget.initial.username);
    _passCtrl = TextEditingController(text: widget.initial.password);
    _driverCtrl = TextEditingController(text: widget.initial.pathToDriver);
  }

  @override
  void dispose() {
    _dsnCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _driverCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const ExpressiveDialogHeader(
        icon: Icons.settings_ethernet_rounded,
        title: 'Połączenie ODBC (Symfonia)',
        subtitle: 'Wyłącznie odczyt (SELECT) — brak zapisu do bazy księgowej',
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _dsnCtrl,
              decoration: const InputDecoration(
                labelText: 'Nazwa DSN (ODBC)',
                hintText: 'Symfonia2',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _userCtrl,
              decoration: const InputDecoration(
                labelText: 'Użytkownik',
                hintText: 'np. login_odbc',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passCtrl,
              obscureText: _obscurePassword,
              decoration: InputDecoration(
                labelText: 'Hasło',
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _driverCtrl,
              decoration: const InputDecoration(
                labelText: 'Ścieżka do sterownika ODBC (opcjonalnie)',
                hintText:
                    'Zostaw puste dla automatycznego wykrywania Windows',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            setState(() {
              _dsnCtrl.text = SymfoniaOdbcConfig.defaultDsn;
              _userCtrl.text = SymfoniaOdbcConfig.defaultUsername;
              _passCtrl.text = SymfoniaOdbcConfig.defaultPassword;
              _driverCtrl.clear();
            });
          },
          child: const Text('Domyślne'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          onPressed: () {
            final dsn = _dsnCtrl.text.trim();
            if (dsn.isEmpty) return;
            Navigator.of(context).pop(
              SymfoniaOdbcConfig(
                dsn: dsn,
                username: _userCtrl.text.trim(),
                password: _passCtrl.text,
                pathToDriver: _driverCtrl.text.trim(),
              ),
            );
          },
          child: const Text('Zapisz i połącz'),
        ),
      ],
    );
  }
}
