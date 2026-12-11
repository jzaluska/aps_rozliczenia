import 'dart:io';

import 'package:aps_rozliczenia/services/desktop_file_dialog_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DesktopFileDialogService on Linux', () {
    const apsFilter = FileDialogFilter(
      label: 'Plik ustawień APS',
      extensions: ['apsconfig'],
    );

    test('prefers kdialog on KDE/Plasma and passes Qt name filter', () async {
      String? invokedExecutable;
      List<String>? invokedArgs;

      final selected = await DesktopFileDialogService.pickOpenFile(
        title: 'Importuj ustawienia APS Rozliczenia',
        filters: const [apsFilter],
        initialDirectory: '/home/user/Pobrane',
        operatingSystemOverride: 'linux',
        environment: const {'XDG_CURRENT_DESKTOP': 'KDE'},
        processRunner: (executable, arguments, {stdoutEncoding}) async {
          invokedExecutable = executable;
          invokedArgs = arguments;
          return ProcessResult(0, 0, '/home/user/Pobrane/backup.apsconfig\n', '');
        },
      );

      expect(selected, '/home/user/Pobrane/backup.apsconfig');
      expect(invokedExecutable, 'kdialog');
      expect(invokedArgs, [
        '--title',
        'Importuj ustawienia APS Rozliczenia',
        '--getopenfilename',
        '/home/user/Pobrane',
        'Plik ustawień APS (*.apsconfig);;Wszystkie pliki (*)',
      ]);
    });

    test('prefers zenity on GNOME and falls back to kdialog when missing',
        () async {
      final tried = <String>[];

      final selected = await DesktopFileDialogService.pickOpenFile(
        title: 'Importuj ustawienia APS Rozliczenia',
        filters: const [apsFilter],
        initialDirectory: '/home/user/Downloads',
        operatingSystemOverride: 'linux',
        environment: const {'XDG_CURRENT_DESKTOP': 'GNOME'},
        processRunner: (executable, arguments, {stdoutEncoding}) async {
          tried.add(executable);
          if (executable == 'zenity') {
            throw const ProcessException('zenity', [], 'No such file', 2);
          }
          return ProcessResult(0, 0, '/home/user/Downloads/cfg.apsconfig\n', '');
        },
      );

      expect(tried, ['zenity', 'kdialog']);
      expect(selected, '/home/user/Downloads/cfg.apsconfig');
    });

    test('returns null immediately without trying fallback when user cancels',
        () async {
      final tried = <String>[];

      final selected = await DesktopFileDialogService.pickOpenFile(
        title: 'Importuj ustawienia APS Rozliczenia',
        filters: const [apsFilter],
        initialDirectory: '/home/user',
        operatingSystemOverride: 'linux',
        environment: const {'XDG_CURRENT_DESKTOP': 'KDE'},
        processRunner: (executable, arguments, {stdoutEncoding}) async {
          tried.add(executable);
          return ProcessResult(0, 1, '', '');
        },
      );

      expect(tried, ['kdialog']);
      expect(selected, isNull);
    });

    test('save dialog appends default extension when user omits it', () async {
      List<String>? invokedArgs;

      final selected = await DesktopFileDialogService.pickSaveFile(
        title: 'Eksportuj ustawienia APS Rozliczenia',
        filters: const [apsFilter],
        defaultFileName: 'aps_rozliczenia_ustawienia.apsconfig',
        defaultExtension: 'apsconfig',
        initialDirectory: '/home/user/Pulpit',
        operatingSystemOverride: 'linux',
        environment: const {'XDG_CURRENT_DESKTOP': 'KDE'},
        processRunner: (executable, arguments, {stdoutEncoding}) async {
          invokedArgs = arguments;
          return ProcessResult(0, 0, '/home/user/Pulpit/moje_ustawienia\n', '');
        },
      );

      expect(selected, '/home/user/Pulpit/moje_ustawienia.apsconfig');
      expect(invokedArgs, [
        '--title',
        'Eksportuj ustawienia APS Rozliczenia',
        '--getsavefilename',
        '/home/user/Pulpit/aps_rozliczenia_ustawienia.apsconfig',
        'Plik ustawień APS (*.apsconfig);;Wszystkie pliki (*)',
      ]);
    });

    test('throws descriptive StateError when no Linux dialog tool is installed',
        () async {
      await expectLater(
        () => DesktopFileDialogService.pickOpenFile(
          title: 'Importuj ustawienia APS Rozliczenia',
          filters: const [apsFilter],
          operatingSystemOverride: 'linux',
          environment: const {'XDG_CURRENT_DESKTOP': 'KDE'},
          processRunner: (executable, arguments, {stdoutEncoding}) async {
            throw ProcessException(executable, arguments, 'Not found', 2);
          },
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('kdialog'),
          ),
        ),
      );
    });

    test('zenity receives trailing slash for open directory and filters',
        () async {
      List<String>? invokedArgs;

      final selected = await DesktopFileDialogService.pickOpenFile(
        title: 'Importuj ustawienia',
        filters: const [apsFilter],
        initialDirectory: '/home/user/Downloads',
        operatingSystemOverride: 'linux',
        environment: const {'XDG_CURRENT_DESKTOP': 'GNOME'},
        processRunner: (executable, arguments, {stdoutEncoding}) async {
          invokedArgs = arguments;
          return ProcessResult(0, 0, '/home/user/Downloads/a.apsconfig', '');
        },
      );

      expect(selected, '/home/user/Downloads/a.apsconfig');
      expect(invokedArgs, [
        '--file-selection',
        '--title=Importuj ustawienia',
        '--filename=/home/user/Downloads/',
        '--file-filter=Plik ustawień APS (*.apsconfig) | *.apsconfig',
        '--file-filter=Wszystkie pliki | *',
      ]);
    });
  });
}
