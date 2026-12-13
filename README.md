# APS Rozliczenia

Aplikacja desktopowa Windows (Flutter) do rozliczania aut, towarów, cen sprzedaży, dokumentów PZ (Symfonia) oraz zysków.

## Jak aplikacja łączy się z bazami danych

Aplikacja korzysta z dwóch niezależnych baz danych:

1. **MySQL (główna baza aplikacji — bezpośrednie połączenie TCP `mysql1`)**
   - Przechowuje tabelę aut, towarów, cen zakupu/sprzedaży, kosztów transportu i agencji oraz rozliczeń zysków.
   - Konfiguracja znajduje się w zakładce **Ustawienia → Baza danych MySQL**.
2. **Symfonia (ODBC — wyłącznie odczyt `SELECT`)**
   - Używana w zakładce **PZ** do odczytu dokumentów PZ, dostawców i sprzedaży z bazy Symfonia.
   - Obsługuje **bezpośrednie połączenie (Serwer SQL + Baza danych przez `SQLDriverConnectW`)** — nie wymaga ręcznego zakładania źródła DSN w `odbcad32.exe` na drugim komputerze — oraz opcjonalnie klasyczne źródło Windows DSN (np. `Symfonia2`).
   - Każde zapytanie SQL przechodzi przez blokadę `SymfoniaPzService.assertReadOnlySql` (dozwolony wyłącznie pojedynczy `SELECT` / `WITH ... SELECT`).
   - Konfiguracja znajduje się w **Ustawienia → Symfonia (ODBC)** lub pod ikoną ustawień na zakładce **PZ**.

## Bezpieczne przechowywanie konfiguracji (Windows DPAPI)

Aplikacja **nie wymaga pliku `.env`** i nie zapisuje żadnych haseł w folderze programu (`Program Files`).
Wszystkie ustawienia użytkownika przechowywane są w profilu bieżącego użytkownika Windows:

```text
%APPDATA%\aps_rozliczenia\
├── database_config.json   # MySQL (hasło szyfrowane Windows DPAPI)
├── symfonia_config.json   # Symfonia ODBC (hasło szyfrowane Windows DPAPI)
├── sync_config.json       # Google Sheets / Excel (tokeny szyfrowane Windows DPAPI)
├── sledzik_config.json    # Śledzik IMAP i reguły ETA (hasło szyfrowane Windows DPAPI)
├── sledzik_cache.json     # Lokalna pamięć podręczna ostatniego sprawdzenia Śledzika
├── app_settings.json      # Motyw jasny/ciemny i kolor przewodni
├── window_state.json      # Pozycja, rozmiar i stan maksymalizacji okna
└── backups\               # Automatyczne kopie przed importem z arkuszy
```

- Hasła i tokeny są szyfrowane natywnym Win32 API **DPAPI** (`CryptProtectData` / `CryptUnprotectData` z `crypt32.dll`, prefiks `dpapi:`).
- Odszyfrowanie jest możliwe **wyłącznie na tym samym koncie użytkownika Windows** (skopiowanie plików JSON z `%APPDATA%` na inny komputer nie pozwala odczytać haseł).
- Aktualizacje i reinstalacje aplikacji (instalator `.exe`) **nie usuwają** folderu `%APPDATA%\aps_rozliczenia\`.

## Przenoszenie ustawień na inny komputer (jeden plik `.apsconfig`)

W zakładce **Ustawienia → Przenoszenie ustawień** dostępny jest eksport i import całej konfiguracji (MySQL, Symfonia, Google Sheets / Excel, wygląd):

1. Na skonfigurowanym komputerze kliknij **Eksportuj do pliku**, wpisz hasło zabezpieczające plik i zapisz plik `.apsconfig`.
   - Jeśli Symfonia była podłączona przez lokalne źródło Windows DSN (np. `Symfonia2`), eksporter automatycznie odczyta z rejestru Windows nazwę serwera SQL, bazę danych oraz sterownik i zapisze je w pliku eksportu.
2. Przekaż plik `.apsconfig` oraz instalator `.exe` na drugi komputer.
3. Po zainstalowaniu i uruchomieniu aplikacji na drugim komputerze wejdź w **Ustawienia → Importuj z pliku**, wskaż plik `.apsconfig` i podaj hasło.
   - Połączenia zostaną zapisane lokalnie z szyfrowaniem **Windows DPAPI** nowego użytkownika, a Symfonia połączy się bezpośrednio bez ręcznej konfiguracji ODBC w Windows.

## Budowanie lokalne (Windows)

```powershell
flutter pub get
flutter analyze
flutter test
flutter build windows --release
```

Aby zbudować lokalnie instalator `.exe` (wymaga Inno Setup 6):

```powershell
iscc /DAppVersion=1.0.0 installer\aps_rozliczenia.iss
```

## Automatyczne budowanie `.exe` na GitHub Actions

Repozytorium ma skonfigurowane dwa workflow GitHub Actions:

- `.github/workflows/ci.yml` — uruchamia `flutter analyze`, `flutter test`, buduje instalator `.exe` i paczkę przenośną `.zip` przy każdym pushu do `main`/`master` (lub ręcznie przez **Actions → CI & Windows Build → Run workflow**) oraz udostępnia je w sekcji **Artifacts** uruchomienia.
- `.github/workflows/release.yml` — uruchamiany tagiem `vX.Y.Z` (lub ręcznie przez **Actions → Release Windows Build → Run workflow**), buduje wersję Windows x64, uruchamia testy i publikuje **GitHub Release**:

```powershell
git tag v1.0.0
git push origin v1.0.0
```

GitHub Actions automatycznie załączy do wydania:
- `aps_rozliczenia-X.Y.Z-windows-x64-setup.exe` — instalator Windows (Inno Setup),
- `aps_rozliczenia-X.Y.Z-windows-x64-portable.zip` — wersja przenośna bez instalacji,
- `SHA256SUMS.txt` — sumy kontrolne SHA-256.
