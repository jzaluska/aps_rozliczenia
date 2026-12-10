import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Native Win32 `CRYPTOAPI_BLOB` (`DATA_BLOB`) structure.
final class _DataBlob extends Struct {
  @Uint32()
  external int cbData;

  external Pointer<Uint8> pbData;
}

typedef _CryptProtectDataNative = Int32 Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Utf16> szDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  Uint32 dwFlags,
  Pointer<_DataBlob> pDataOut,
);
typedef _CryptProtectDataDart = int Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Utf16> szDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  int dwFlags,
  Pointer<_DataBlob> pDataOut,
);

typedef _CryptUnprotectDataNative = Int32 Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Pointer<Utf16>> ppszDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  Uint32 dwFlags,
  Pointer<_DataBlob> pDataOut,
);
typedef _CryptUnprotectDataDart = int Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Pointer<Utf16>> ppszDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  int dwFlags,
  Pointer<_DataBlob> pDataOut,
);

typedef _LocalFreeNative = Pointer<Void> Function(Pointer<Void> hMem);
typedef _LocalFreeDart = Pointer<Void> Function(Pointer<Void> hMem);

/// Encrypts and decrypts secrets using Windows DPAPI (`CryptProtectData` /
/// `CryptUnprotectData`) bound to the current Windows user account.
///
/// Encrypted values are stored with the `dpapi:` prefix followed by Base64 bytes,
/// allowing seamless migration from legacy plaintext fields while ensuring
/// secrets cannot be decrypted by other users or on other machines.
class WindowsDpapiCrypto {
  const WindowsDpapiCrypto._();

  static const String prefix = 'dpapi:';
  static const int _cryptProtectUiForbidden = 0x01;
  static final Uint8List _entropyBytes =
      Uint8List.fromList(utf8.encode('aps_rozliczenia_dpapi_v1'));

  static _CryptProtectDataDart? _protectFn;
  static _CryptUnprotectDataDart? _unprotectFn;
  static _LocalFreeDart? _localFreeFn;
  static bool _initialized = false;

  static bool get isSupported => Platform.isWindows;

  static void _ensureLoaded() {
    if (_initialized) return;
    _initialized = true;
    if (!Platform.isWindows) return;

    final crypt32 = DynamicLibrary.open('crypt32.dll');
    final kernel32 = DynamicLibrary.open('kernel32.dll');

    _protectFn = crypt32.lookupFunction<_CryptProtectDataNative,
        _CryptProtectDataDart>('CryptProtectData');
    _unprotectFn = crypt32.lookupFunction<_CryptUnprotectDataNative,
        _CryptUnprotectDataDart>('CryptUnprotectData');
    _localFreeFn =
        kernel32.lookupFunction<_LocalFreeNative, _LocalFreeDart>('LocalFree');
  }

  /// Returns `true` if [value] is already encrypted with the DPAPI prefix.
  static bool isProtected(String value) => value.startsWith(prefix);

  /// Encrypts [plaintext] for the current Windows user account.
  ///
  /// Empty strings are returned unchanged. On non-Windows platforms this
  /// returns [plaintext] unmodified.
  static String protect(String plaintext) {
    if (plaintext.isEmpty) return '';
    if (!Platform.isWindows) return plaintext;

    _ensureLoaded();
    final protectFn = _protectFn;
    final localFreeFn = _localFreeFn;
    if (protectFn == null || localFreeFn == null) return plaintext;

    final plainBytes = utf8.encode(plaintext);
    final inData = calloc<Uint8>(plainBytes.length);
    final inBlob = calloc<_DataBlob>();
    final entropyData = calloc<Uint8>(_entropyBytes.length);
    final entropyBlob = calloc<_DataBlob>();
    final outBlob = calloc<_DataBlob>();

    try {
      inData.asTypedList(plainBytes.length).setAll(0, plainBytes);
      inBlob.ref
        ..cbData = plainBytes.length
        ..pbData = inData;

      entropyData.asTypedList(_entropyBytes.length).setAll(0, _entropyBytes);
      entropyBlob.ref
        ..cbData = _entropyBytes.length
        ..pbData = entropyData;

      final ok = protectFn(
        inBlob,
        nullptr,
        entropyBlob,
        nullptr,
        nullptr,
        _cryptProtectUiForbidden,
        outBlob,
      );
      if (ok == 0 || outBlob.ref.pbData == nullptr || outBlob.ref.cbData <= 0) {
        throw StateError('Nie udało się zaszyfrować hasła przez Windows DPAPI.');
      }

      try {
        final encrypted =
            Uint8List.fromList(outBlob.ref.pbData.asTypedList(outBlob.ref.cbData));
        return '$prefix${base64Encode(encrypted)}';
      } finally {
        localFreeFn(outBlob.ref.pbData.cast());
      }
    } finally {
      calloc.free(inData);
      calloc.free(inBlob);
      calloc.free(entropyData);
      calloc.free(entropyBlob);
      calloc.free(outBlob);
    }
  }

  /// Decrypts a DPAPI-protected string produced by [protect].
  ///
  /// Legacy values without the `dpapi:` prefix are returned as-is so existing
  /// configs keep working and get transparently re-encrypted on next save.
  static String unprotect(String stored) {
    if (stored.isEmpty || !stored.startsWith(prefix)) {
      return stored;
    }
    if (!Platform.isWindows) {
      return '';
    }

    _ensureLoaded();
    final unprotectFn = _unprotectFn;
    final localFreeFn = _localFreeFn;
    if (unprotectFn == null || localFreeFn == null) return '';

    final Uint8List cipherBytes;
    try {
      cipherBytes = base64Decode(stored.substring(prefix.length));
    } catch (_) {
      return '';
    }
    if (cipherBytes.isEmpty) return '';

    final inData = calloc<Uint8>(cipherBytes.length);
    final inBlob = calloc<_DataBlob>();
    final entropyData = calloc<Uint8>(_entropyBytes.length);
    final entropyBlob = calloc<_DataBlob>();
    final outBlob = calloc<_DataBlob>();

    try {
      inData.asTypedList(cipherBytes.length).setAll(0, cipherBytes);
      inBlob.ref
        ..cbData = cipherBytes.length
        ..pbData = inData;

      entropyData.asTypedList(_entropyBytes.length).setAll(0, _entropyBytes);
      entropyBlob.ref
        ..cbData = _entropyBytes.length
        ..pbData = entropyData;

      final ok = unprotectFn(
        inBlob,
        nullptr,
        entropyBlob,
        nullptr,
        nullptr,
        _cryptProtectUiForbidden,
        outBlob,
      );
      if (ok == 0 || outBlob.ref.pbData == nullptr) {
        return '';
      }

      try {
        final decrypted =
            Uint8List.fromList(outBlob.ref.pbData.asTypedList(outBlob.ref.cbData));
        return utf8.decode(decrypted);
      } finally {
        localFreeFn(outBlob.ref.pbData.cast());
      }
    } finally {
      calloc.free(inData);
      calloc.free(inBlob);
      calloc.free(entropyData);
      calloc.free(entropyBlob);
      calloc.free(outBlob);
    }
  }
}
