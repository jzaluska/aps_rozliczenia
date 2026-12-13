import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Captures an off-screen widget into crisp raster bytes and copies it directly
/// to the system clipboard (Windows Win32 `CF_DIB` + `PNG` via `dart:ffi`).
class ImageClipboardService {
  ImageClipboardService._();

  /// Builds a standard 32-bit bottom-up Windows `CF_DIB` (`BITMAPINFOHEADER` + BGRA)
  /// buffer from top-down RGBA pixel bytes.
  static Uint8List buildWindowsDibBytes({
    required Uint8List rgbaBytes,
    required int width,
    required int height,
  }) {
    const headerSize = 40;
    final pixelByteCount = width * height * 4;
    if (rgbaBytes.length < pixelByteCount) {
      throw ArgumentError(
        'Expected at least $pixelByteCount RGBA bytes, got ${rgbaBytes.length}.',
      );
    }

    final result = Uint8List(headerSize + pixelByteCount);
    final header = ByteData.sublistView(result, 0, headerSize);
    header.setUint32(0, headerSize, Endian.little); // biSize
    header.setInt32(4, width, Endian.little); // biWidth
    header.setInt32(8, height, Endian.little); // biHeight (positive = bottom-up)
    header.setUint16(12, 1, Endian.little); // biPlanes
    header.setUint16(14, 32, Endian.little); // biBitCount
    header.setUint32(16, 0, Endian.little); // biCompression (BI_RGB)
    header.setUint32(20, pixelByteCount, Endian.little); // biSizeImage
    header.setInt32(24, 3780, Endian.little); // biXPelsPerMeter (~96 DPI)
    header.setInt32(28, 3780, Endian.little); // biYPelsPerMeter (~96 DPI)
    header.setUint32(32, 0, Endian.little); // biClrUsed
    header.setUint32(36, 0, Endian.little); // biClrImportant

    final rowBytes = width * 4;
    for (var dstY = 0; dstY < height; dstY++) {
      final srcY = height - 1 - dstY;
      final srcRowStart = srcY * rowBytes;
      final dstRowStart = headerSize + dstY * rowBytes;
      for (var x = 0; x < rowBytes; x += 4) {
        final s = srcRowStart + x;
        final d = dstRowStart + x;
        result[d] = rgbaBytes[s + 2]; // B
        result[d + 1] = rgbaBytes[s + 1]; // G
        result[d + 2] = rgbaBytes[s]; // R
        result[d + 3] = rgbaBytes[s + 3]; // A
      }
    }

    return result;
  }

  /// Renders [widget] off-screen at [logicalWidth] and [pixelRatio], returning
  /// both encoded PNG bytes and raw RGBA pixel bytes + dimensions.
  static Future<({Uint8List pngBytes, Uint8List rgbaBytes, int width, int height})>
      captureWidget({
    required BuildContext context,
    required Widget widget,
    required double logicalWidth,
    double pixelRatio = 2.0,
  }) async {
    final overlay = Overlay.of(context, rootOverlay: true);
    final boundaryKey = GlobalKey();
    final theme = Theme.of(context);
    final directionality = Directionality.of(context);

    final entry = OverlayEntry(
      builder: (_) => Positioned(
        left: -20000,
        top: 0,
        child: IgnorePointer(
          child: Directionality(
            textDirection: directionality,
            child: Theme(
              data: theme,
              child: Material(
                type: MaterialType.transparency,
                child: SizedBox(
                  width: logicalWidth,
                  child: RepaintBoundary(
                    key: boundaryKey,
                    child: widget,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    overlay.insert(entry);
    try {
      // Wait for layout & paint of the off-screen RepaintBoundary.
      await WidgetsBinding.instance.endOfFrame;
      await WidgetsBinding.instance.endOfFrame;

      final boundary =
          boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        throw StateError('Nie udało się wyrenderować karty do zrzutu ekranu.');
      }

      final image = await boundary.toImage(pixelRatio: pixelRatio);
      try {
        final pngData = await image.toByteData(format: ui.ImageByteFormat.png);
        final rgbaData =
            await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        if (pngData == null || rgbaData == null) {
          throw StateError('Nie udało się zakodować obrazu karty.');
        }

        return (
          pngBytes: pngData.buffer.asUint8List(),
          rgbaBytes: rgbaData.buffer.asUint8List(),
          width: image.width,
          height: image.height,
        );
      } finally {
        image.dispose();
      }
    } finally {
      entry.remove();
    }
  }

  /// Captures [widget] and copies the resulting image directly to the clipboard.
  static Future<void> copyWidgetScreenshotToClipboard({
    required BuildContext context,
    required Widget widget,
    double logicalWidth = 900,
    double pixelRatio = 2.0,
  }) async {
    final captured = await captureWidget(
      context: context,
      widget: widget,
      logicalWidth: logicalWidth,
      pixelRatio: pixelRatio,
    );

    if (!Platform.isWindows) {
      throw UnsupportedError(
        'Kopiowanie zrzutu obrazu do schowka jest obsługiwane na systemie Windows.',
      );
    }

    final rgbaBytes = captured.rgbaBytes;
    final width = captured.width;
    final height = captured.height;
    final dibBytes = await Isolate.run(
      () => buildWindowsDibBytes(
        rgbaBytes: rgbaBytes,
        width: width,
        height: height,
      ),
    );

    await _Win32Clipboard.writeImage(
      dibBytes: dibBytes,
      pngBytes: captured.pngBytes,
    );
  }
}

typedef _GlobalAllocNative = Pointer<Void> Function(Uint32 uFlags, IntPtr dwBytes);
typedef _GlobalAllocDart = Pointer<Void> Function(int uFlags, int dwBytes);

typedef _GlobalLockNative = Pointer<Uint8> Function(Pointer<Void> hMem);
typedef _GlobalLockDart = Pointer<Uint8> Function(Pointer<Void> hMem);

typedef _GlobalUnlockNative = Int32 Function(Pointer<Void> hMem);
typedef _GlobalUnlockDart = int Function(Pointer<Void> hMem);

typedef _GlobalFreeNative = Pointer<Void> Function(Pointer<Void> hMem);
typedef _GlobalFreeDart = Pointer<Void> Function(Pointer<Void> hMem);

typedef _OpenClipboardNative = Int32 Function(Pointer<Void> hWndNewOwner);
typedef _OpenClipboardDart = int Function(Pointer<Void> hWndNewOwner);

typedef _EmptyClipboardNative = Int32 Function();
typedef _EmptyClipboardDart = int Function();

typedef _SetClipboardDataNative = Pointer<Void> Function(
  Uint32 uFormat,
  Pointer<Void> hMem,
);
typedef _SetClipboardDataDart = Pointer<Void> Function(
  int uFormat,
  Pointer<Void> hMem,
);

typedef _CloseClipboardNative = Int32 Function();
typedef _CloseClipboardDart = int Function();

typedef _RegisterClipboardFormatANative = Uint32 Function(Pointer<Uint8> name);
typedef _RegisterClipboardFormatADart = int Function(Pointer<Uint8> name);

/// Minimal zero-dependency Win32 clipboard image writer (`CF_DIB` + `PNG`).
class _Win32Clipboard {
  static const int _gmemFixed = 0x0000;
  static const int _gmemMoveable = 0x0002;
  static const int _cfDib = 8;

  static final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');
  static final DynamicLibrary _user32 = DynamicLibrary.open('user32.dll');

  static final _GlobalAllocDart _globalAlloc =
      _kernel32.lookupFunction<_GlobalAllocNative, _GlobalAllocDart>('GlobalAlloc');
  static final _GlobalLockDart _globalLock =
      _kernel32.lookupFunction<_GlobalLockNative, _GlobalLockDart>('GlobalLock');
  static final _GlobalUnlockDart _globalUnlock = _kernel32
      .lookupFunction<_GlobalUnlockNative, _GlobalUnlockDart>('GlobalUnlock');
  static final _GlobalFreeDart _globalFree =
      _kernel32.lookupFunction<_GlobalFreeNative, _GlobalFreeDart>('GlobalFree');

  static final _OpenClipboardDart _openClipboard = _user32
      .lookupFunction<_OpenClipboardNative, _OpenClipboardDart>('OpenClipboard');
  static final _EmptyClipboardDart _emptyClipboard = _user32
      .lookupFunction<_EmptyClipboardNative, _EmptyClipboardDart>('EmptyClipboard');
  static final _SetClipboardDataDart _setClipboardData = _user32
      .lookupFunction<_SetClipboardDataNative, _SetClipboardDataDart>(
    'SetClipboardData',
  );
  static final _CloseClipboardDart _closeClipboard = _user32
      .lookupFunction<_CloseClipboardNative, _CloseClipboardDart>('CloseClipboard');
  static final _RegisterClipboardFormatADart _registerClipboardFormatA = _user32
      .lookupFunction<_RegisterClipboardFormatANative,
          _RegisterClipboardFormatADart>('RegisterClipboardFormatA');

  static int? _pngFormatId;

  static int _getPngFormatId() {
    if (_pngFormatId != null) return _pngFormatId!;
    const ascii = [0x50, 0x4E, 0x47, 0x00]; // "PNG\0"
    final mem = _globalAlloc(_gmemFixed, ascii.length);
    if (mem == nullptr) return 0;
    try {
      final ptr = mem.cast<Uint8>();
      ptr.asTypedList(ascii.length).setAll(0, ascii);
      _pngFormatId = _registerClipboardFormatA(ptr);
      return _pngFormatId!;
    } finally {
      _globalFree(mem);
    }
  }

  static bool _putFormatBytes(int formatId, Uint8List bytes) {
    final hMem = _globalAlloc(_gmemMoveable, bytes.length);
    if (hMem == nullptr) return false;
    final ptr = _globalLock(hMem);
    if (ptr == nullptr) {
      _globalFree(hMem);
      return false;
    }
    ptr.asTypedList(bytes.length).setAll(0, bytes);
    _globalUnlock(hMem);

    final handle = _setClipboardData(formatId, hMem);
    if (handle == nullptr) {
      _globalFree(hMem);
      return false;
    }
    // Ownership of hMem transfers to Windows once SetClipboardData succeeds.
    return true;
  }

  static Future<void> writeImage({
    required Uint8List dibBytes,
    required Uint8List pngBytes,
  }) async {
    var opened = false;
    for (var attempt = 0; attempt < 6; attempt++) {
      if (_openClipboard(nullptr) != 0) {
        opened = true;
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    if (!opened) {
      throw StateError(
        'Nie udało się uzyskać dostępu do schowka Windows (schowek jest zajęty).',
      );
    }

    try {
      if (_emptyClipboard() == 0) {
        throw StateError('Nie udało się wyczyścić schowka Windows.');
      }

      final dibOk = _putFormatBytes(_cfDib, dibBytes);
      final pngFormat = _getPngFormatId();
      final pngOk = pngFormat != 0 && _putFormatBytes(pngFormat, pngBytes);

      if (!dibOk && !pngOk) {
        throw StateError('Nie udało się zapisać obrazu w schowku Windows.');
      }
    } finally {
      _closeClipboard();
    }
  }
}
