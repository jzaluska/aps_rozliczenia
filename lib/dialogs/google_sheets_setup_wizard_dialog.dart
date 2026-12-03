import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/expressive.dart';

/// Guided 4-step dialog for deploying the Google Apps Script Web App bridge.
class GoogleSheetsSetupWizardDialog extends StatefulWidget {
  const GoogleSheetsSetupWizardDialog({
    super.key,
    required this.spreadsheetUrl,
  });

  final String spreadsheetUrl;

  @override
  State<GoogleSheetsSetupWizardDialog> createState() =>
      _GoogleSheetsSetupWizardDialogState();
}

class _GoogleSheetsSetupWizardDialogState
    extends State<GoogleSheetsSetupWizardDialog> {
  String? _scriptCode;
  bool _copiedScript = false;
  bool _copiedUrl = false;

  @override
  void initState() {
    super.initState();
    _loadScript();
  }

  Future<void> _loadScript() async {
    try {
      final code = await rootBundle.loadString('google_apps_script/Code.gs');
      if (mounted) setState(() => _scriptCode = code);
    } catch (_) {
      if (mounted) {
        setState(
          () => _scriptCode =
              '// Otwórz plik google_apps_script/Code.gs w folderze projektu.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      title: const ExpressiveDialogHeader(
        icon: Icons.integration_instructions_outlined,
        title: 'Jednorazowa konfiguracja Google Sheets',
        subtitle: '4 proste kroki — bez zakładania konta Google Cloud',
      ),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _WizardStep(
                number: '1',
                title: 'Otwórz swój Arkusz Google i wejdź w Apps Script',
                description:
                    'W otwartym arkuszu kliknij w górnym menu: Rozszerzenia → Apps Script.',
                action: OutlinedButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: widget.spreadsheetUrl),
                    );
                    if (!mounted) return;
                    setState(() => _copiedUrl = true);
                  },
                  icon: Icon(
                    _copiedUrl ? Icons.check : Icons.copy,
                    size: 16,
                  ),
                  label: Text(
                    _copiedUrl
                        ? 'Skopiowano link arkusza'
                        : 'Kopiuj link arkusza',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _WizardStep(
                number: '2',
                title: 'Wklej gotowy skrypt synchronizacji',
                description:
                    'Usuń domyślną pustą funkcję myFunction(), wklej skopiowany kod poniżej i kliknij ikonę dyskietki (Zapisz). '
                    'Opcjonalnie w linii API_TOKEN możesz wpisać własne hasło.',
                action: FilledButton.icon(
                  onPressed: _scriptCode == null
                      ? null
                      : () async {
                          await Clipboard.setData(
                            ClipboardData(text: _scriptCode!),
                          );
                          if (!mounted) return;
                          setState(() => _copiedScript = true);
                        },
                  icon: Icon(
                    _copiedScript ? Icons.check : Icons.content_copy,
                    size: 16,
                  ),
                  label: Text(
                    _copiedScript
                        ? 'Skopiowano cały skrypt Code.gs!'
                        : 'Kopiuj gotowy skrypt (Code.gs)',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const _WizardStep(
                number: '3',
                title: 'Wdróż jako Aplikację internetową (Web App)',
                description:
                    'Kliknij niebieski przycisk Wdróż (prawy górny róg) → Nowe wdrożenie → ikona koła zębatego → Aplikacja internetowa:\n'
                    '• Wykonaj jako: Ja (Twój adres Gmail)\n'
                    '• Kto ma dostęp: Każdy\n'
                    'Kliknij Wdróż i jednorazowo zezwól na dostęp do swojego arkusza '
                    '(jeśli pojawi się ekran „Google nie zweryfikowało tej aplikacji”, kliknij Zaawansowane → Przejdź do projektu).',
              ),
              const SizedBox(height: 12),
              const _WizardStep(
                number: '4',
                title: 'Wklej wygenerowany link w Ustawieniach',
                description:
                    'Skopiuj „URL aplikacji internetowej” (kończy się na /exec), wklej go w polu „Link Web App” w Ustawieniach i kliknij „Zapisz i sprawdź połączenie”.',
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'Wskazówka: jeśli kiedykolwiek zaktualizujesz kod w Apps Script, '
                  'użyj „Wdróż → Zarządzaj wdrożeniami → Edytuj → Nowa wersja”, '
                  'wtedy adres URL w programie pozostanie taki sam.',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Zamknij'),
        ),
      ],
    );
  }
}

class _WizardStep extends StatelessWidget {
  const _WizardStep({
    required this.number,
    required this.title,
    required this.description,
    this.action,
  });

  final String number;
  final String title;
  final String description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            number,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: scheme.onPrimaryContainer,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              Text(
                description,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                    ),
              ),
              if (action != null) ...[
                const SizedBox(height: 8),
                action!,
              ],
            ],
          ),
        ),
      ],
    );
  }
}
