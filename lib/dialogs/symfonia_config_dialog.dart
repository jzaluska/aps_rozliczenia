import 'package:material_ui/material_ui.dart';

import '../services/symfonia_pz_service.dart';
import '../services/windows_odbc_helper.dart';
import '../widgets/expressive.dart';

/// Dialog for configuring Symfonia ODBC access (read-only), supporting both
/// DSN-less direct SQL Server connections and traditional Windows DSN names.
class SymfoniaConfigDialog extends StatefulWidget {
  const SymfoniaConfigDialog({super.key, required this.initial});

  final SymfoniaOdbcConfig initial;

  @override
  State<SymfoniaConfigDialog> createState() => _SymfoniaConfigDialogState();
}

class _SymfoniaConfigDialogState extends State<SymfoniaConfigDialog> {
  late final TextEditingController _serverCtrl;
  late final TextEditingController _databaseCtrl;
  late final TextEditingController _dsnCtrl;
  late final TextEditingController _userCtrl;
  late final TextEditingController _passCtrl;
  late final TextEditingController _driverCtrl;
  late String _odbcDriver;
  late bool _trustServerCertificate;
  bool _obscurePassword = true;
  bool _isError = false;
  String? _infoMessage;

  @override
  void initState() {
    super.initState();
    _serverCtrl = TextEditingController(text: widget.initial.server);
    _databaseCtrl = TextEditingController(text: widget.initial.database);
    _dsnCtrl = TextEditingController(text: widget.initial.dsn);
    _userCtrl = TextEditingController(text: widget.initial.username);
    _passCtrl = TextEditingController(text: widget.initial.password);
    _driverCtrl = TextEditingController(text: widget.initial.pathToDriver);
    _odbcDriver = widget.initial.odbcDriver;
    _trustServerCertificate = widget.initial.trustServerCertificate;
  }

  @override
  void dispose() {
    _serverCtrl.dispose();
    _databaseCtrl.dispose();
    _dsnCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _driverCtrl.dispose();
    super.dispose();
  }

  void _fillFromWindowsDsn() {
    final dsnName = _dsnCtrl.text.trim().isNotEmpty
        ? _dsnCtrl.text.trim()
        : SymfoniaOdbcConfig.defaultDsn;
    final details = WindowsOdbcHelper.readDsnDetails(dsnName);
    if (details == null || !details.hasServerAndDatabase) {
      setState(() {
        _isError = true;
        _infoMessage =
            'Nie znaleziono danych serwera dla DSN „$dsnName” w rejestrze Windows.';
      });
      return;
    }

    setState(() {
      _dsnCtrl.text = details.dsnName;
      _serverCtrl.text = details.server;
      _databaseCtrl.text = details.database;
      if (_userCtrl.text.trim().isEmpty && details.lastUser.isNotEmpty) {
        _userCtrl.text = details.lastUser;
      }
      _odbcDriver = details.driverName;
      _trustServerCertificate = details.trustServerCertificate;
      _isError = false;
      _infoMessage =
          'Wczytano dane z DSN Windows (${details.server} / ${details.database}).';
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      title: const ExpressiveDialogHeader(
        icon: Icons.settings_ethernet_rounded,
        title: 'Połączenie ODBC (Symfonia)',
        subtitle: 'Wyłącznie odczyt (SELECT) — brak zapisu do bazy księgowej',
      ),
      content: ResponsiveDialogContent(
        preferredWidth: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final serverField = TextField(
                    controller: _serverCtrl,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Serwer SQL (zalecane)',
                      hintText: r'np. SERWER\SQLEXPRESS',
                    ),
                  );
                  final dbField = TextField(
                    controller: _databaseCtrl,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Baza danych',
                      hintText: 'Symfonia4',
                    ),
                  );
                  if (constraints.maxWidth >= 420) {
                    return Row(
                      children: [
                        Expanded(flex: 3, child: serverField),
                        const SizedBox(width: 10),
                        Expanded(flex: 2, child: dbField),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      serverField,
                      const SizedBox(height: 12),
                      dbField,
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final dsnField = TextField(
                    controller: _dsnCtrl,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Nazwa DSN (ODBC)',
                      hintText: 'Opcjonalnie, jeśli podano serwer i bazę',
                    ),
                  );
                  final dsnBtn = TextButton.icon(
                    onPressed: _fillFromWindowsDsn,
                    icon: const Icon(Icons.manage_search_rounded, size: 18),
                    label: const Text('Z DSN Windows'),
                  );
                  if (constraints.maxWidth >= 420) {
                    return Row(
                      children: [
                        Expanded(child: dsnField),
                        const SizedBox(width: 8),
                        dsnBtn,
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      dsnField,
                      const SizedBox(height: 6),
                      Align(alignment: Alignment.centerLeft, child: dsnBtn),
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final userField = TextField(
                    controller: _userCtrl,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Użytkownik',
                      hintText: 'np. login_odbc',
                    ),
                  );
                  final passField = TextField(
                    controller: _passCtrl,
                    obscureText: _obscurePassword,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: 'Hasło',
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                      ),
                    ),
                  );
                  if (constraints.maxWidth >= 420) {
                    return Row(
                      children: [
                        Expanded(child: userField),
                        const SizedBox(width: 10),
                        Expanded(child: passField),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      userField,
                      const SizedBox(height: 12),
                      passField,
                    ],
                  );
                },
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
              if (_infoMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _infoMessage!,
                  style: textTheme.bodySmall?.copyWith(
                    color: _isError ? scheme.error : scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            setState(() {
              _dsnCtrl.text = SymfoniaOdbcConfig.defaultDsn;
              _serverCtrl.clear();
              _databaseCtrl.clear();
              _userCtrl.text = SymfoniaOdbcConfig.defaultUsername;
              _passCtrl.text = SymfoniaOdbcConfig.defaultPassword;
              _driverCtrl.clear();
              _odbcDriver = '';
              _trustServerCertificate = false;
              _isError = false;
              _infoMessage = null;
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
            final candidate = widget.initial.copyWith(
              dsn: _dsnCtrl.text.trim(),
              server: _serverCtrl.text.trim(),
              database: _databaseCtrl.text.trim(),
              odbcDriver: _odbcDriver,
              trustServerCertificate: _trustServerCertificate,
              username: _userCtrl.text.trim(),
              password: _passCtrl.text,
              pathToDriver: _driverCtrl.text.trim(),
            );
            if (!candidate.isValid) {
              setState(() {
                _isError = true;
                _infoMessage =
                    'Podaj serwer SQL i bazę danych lub nazwę źródła ODBC (DSN).';
              });
              return;
            }
            Navigator.of(context).pop(candidate);
          },
          child: const Text('Zapisz i połącz'),
        ),
      ],
    );
  }
}
