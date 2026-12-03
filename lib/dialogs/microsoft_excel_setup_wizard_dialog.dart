import 'package:material_ui/material_ui.dart';

/// Concise instructions for connecting an Excel (.xlsx) workbook either via a
/// local Windows OneDrive folder or directly through Microsoft 365 (Graph API).
class MicrosoftExcelSetupWizardDialog extends StatelessWidget {
  const MicrosoftExcelSetupWizardDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 740, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      Icons.table_view_outlined,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Podłączenie pliku Excel / OneDrive',
                          style: textTheme.titleLarge,
                        ),
                        Text(
                          'Tryb wyłącznie do odczytu — program nigdy nie zapisuje zmian w pliku Excel.',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Zamknij',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _OptionCard(
                        badge: 'NAJSZYBSZY',
                        title: 'Opcja 1: Plik Excel z folderu OneDrive na komputerze',
                        description:
                            'Jeśli masz na Windows włączoną aplikację OneDrive, plik jest automatycznie '
                            'synchronizowany na dysku — nie wymaga żadnej rejestracji w chmurze.',
                        steps: const [
                          'Wybierz tryb „Plik na dysku / OneDrive” w Ustawieniach.',
                          'Kliknij „Wybierz plik .xlsx” i wskaż swój plik w folderze OneDrive.',
                          'Opcjonalnie wybierz nazwę zakładki (domyślnie program sam wykryje arkusz z kolumną „NR AUTA”).',
                          'Kliknij „Zapisz i sprawdź” — gotowe.',
                        ],
                      ),
                      const SizedBox(height: 14),
                      _OptionCard(
                        badge: 'CHMURA M365',
                        title: 'Opcja 2: Bezpośrednie logowanie Microsoft 365 (OneDrive Online)',
                        description:
                            'Pobiera plik bezpośrednio z chmury Microsoft 365 za pomocą uprawnień '
                            'wyłącznie do odczytu (Files.Read).',
                        steps: const [
                          'Wejdź na portal.azure.com (lub entra.microsoft.com) → App registrations → New registration.',
                          'Wpisz nazwę (np. „APS Rozliczenia”), jako typ konta wybierz „Accounts in any organizational directory and personal Microsoft accounts”.',
                          'W polu Redirect URI wybierz „Public client/native (mobile & desktop)” i wpisz: http://localhost',
                          'W zakładce API permissions → Add a permission → Microsoft Graph → Delegated permissions dodaj: Files.Read oraz User.Read.',
                          'Skopiuj „Application (client) ID”, wklej go w Ustawieniach, wklej link do pliku z OneDrive / SharePoint i kliknij „Zaloguj przez Microsoft”.',
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Zamknij'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OptionCard extends StatelessWidget {
  const _OptionCard({
    required this.badge,
    required this.title,
    required this.description,
    required this.steps,
  });

  final String badge;
  final String title;
  final String description;
  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            description,
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${i + 1}. ',
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: scheme.primary,
                    ),
                  ),
                  Expanded(
                    child: Text(steps[i], style: textTheme.bodySmall),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
