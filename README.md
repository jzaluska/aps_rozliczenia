# APS Rozliczenia

Aplikacja desktopowa Windows (Flutter) do rozliczania aut, towarów, cen sprzedaży, dokumentów PZ (Symfonia) oraz zysków.

## Jak aplikacja łączy się z bazami danych

Aplikacja korzysta z dwóch niezależnych baz danych:

1. **MySQL (główna baza aplikacji — bezpośrednie połączenie TCP `mysql1`)**
   - Przechowuje tabelę aut, towarów, cen zakupu/sprzedaży, kosztów transportu i agencji oraz rozliczeń zysków.
   - Konfiguracja znajduje się w zakładce **Ustawienia → Baza danych MySQL**.
2. **Symfonia (ODBC — wyłącznie odczyt `SELECT`)**
   - Używana w zakładce **PZ** do odczytu dokumentów PZ, dostawców i sprzedaży przez lokalne źródło Windows ODBC (np. `Symfonia2`).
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
├── app_settings.json      # Motyw jasny/ciemny i kolor przewodni
└── backups\               # Automatyczne kopie przed importem z arkuszy
```

- Hasła i tokeny są szyfrowane natywnym Win32 API **DPAPI** (`CryptProtectData` / `CryptUnprotectData` z `crypt32.dll`, prefiks `dpapi:`).
- Odszyfrowanie jest możliwe **wyłącznie na tym samym koncie użytkownika Windows** (skopiowanie pliku JSON na inny komputer lub konto nie pozwala odczytać haseł).
- Aktualizacje i reinstalacje aplikacji (instalator, Winget, Chocolatey) **nie usuwają** folderu `%APPDATA%\aps_rozliczenia\`.

## Budowanie lokalne (Windows)

```powershell
flutter pub get
flutter analyze
flutter test
flutter build windows --release
```

Aby zbudować lokalnie instalator `.exe` (wymaga Inno Setup 6 — np. `winget install JRSoftware.InnoSetup`):

```powershell
iscc /DAppVersion=1.0.0 installer\aps_rozliczenia.iss
```

## Automatyczne wydania na GitHub Releases

Repozytorium ma skonfigurowane workflow GitHub Actions:

- `.github/workflows/ci.yml` — uruchamia `flutter analyze` i `flutter test` przy każdym pushu / PR.
- `.github/workflows/release.yml` — automatycznie buduje wersję Windows x64, uruchamia testy i tworzy GitHub Release po wypchnięciu taga `vX.Y.Z` (lub ręcznie przez zakładkę **Actions → Release Windows Build → Run workflow**):

```powershell
git tag v1.0.0
git push origin v1.0.0
```

GitHub Actions automatycznie załączy do wydania:
- `aps_rozliczenia-X.Y.Z-windows-x64-setup.exe` — instalator Inno Setup (obsługuje tryb cichy dla Winget i Chocolatey),
- `aps_rozliczenia-X.Y.Z-windows-x64-portable.zip` — wersja przenośna bez instalacji,
- `aps-rozliczenia.X.Y.Z.nupkg` — gotowa paczka Chocolatey,
- `winget-manifests-X.Y.Z.zip` — gotowe manifesty WinGet z uzupełnioną sumą SHA-256,
- `SHA256SUMS.txt` — sumy kontrolne SHA-256.

## Dystrybucja przez Winget

Szablony manifestów znajdują się w `packaging/winget/` (`APS.APSRozliczenia`).

1. Po opublikowaniu wydania na GitHub pobierz `winget-manifests-X.Y.Z.zip` z GitHub Release (lub zaktualizuj lokalnie: `.\scripts\update_packaging.ps1 -Version 1.0.0 -InstallerSha256 <SHA256>`).
2. Wyślij manifesty do repozytorium `microsoft/winget-pkgs` (lub użyj narzędzia Microsoft `wingetcreate`):
   ```powershell
   winget install Microsoft.WingetCreate
   wingetcreate submit packaging\winget
   ```
3. Po akceptacji PR użytkownicy instalują i aktualizują aplikację poleceniem:
   ```powershell
   winget install APS.APSRozliczenia
   winget upgrade APS.APSRozliczenia
   ```

> **Uwaga:** dla aplikacji wewnętrznej (firmowej) repozytorium GitHub musi być publiczne dla publicznego `winget-pkgs` / Chocolatey Community Repository, albo można udostępniać instalator w prywatnym źródle Winget / wewnętrznym serwerze NuGet dla Chocolatey.

## Dystrybucja przez Chocolatey

Szablon paczki znajduje się w `packaging/chocolatey/` (`aps-rozliczenia`).

1. Pobierz gotowy plik `aps-rozliczenia.X.Y.Z.nupkg` z GitHub Release (lub zbuduj lokalnie po uruchomieniu `scripts/update_packaging.ps1`: `choco pack packaging\chocolatey\aps-rozliczenia.nuspec`).
2. Opublikuj do Chocolatey Community Repository lub firmowego serwera Chocolatey/NuGet:
   ```powershell
   choco push dist\aps-rozliczenia.1.0.0.nupkg --source https://push.chocolatey.org/ --api-key <TWÓJ_KLUCZ_API>
   ```
3. Instalacja i aktualizacja u użytkowników:
   ```powershell
   choco install aps-rozliczenia -y
   choco upgrade aps-rozliczenia -y
   ```
