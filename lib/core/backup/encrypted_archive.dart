import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'backup_payload.dart';

export 'backup_payload.dart';

/// Authenticated AES-256-GCM + PBKDF2-HMAC-SHA256 `.qradar` archive codec
/// running off the UI thread via `Isolate.run` (`UC-11.3`, `UC-11.4`).
class EncryptedArchive {
  static const List<int> magicBytes = [0x51, 0x52, 0x44, 0x52]; // "QRDR"
  static const int archiveVersion = 2;
  static const int defaultIterations = 100000;
  static const int minPassphraseLength = 8;
  static const int _saltLen = 16;
  static const int _nonceLen = 12;
  static const int _macLen = 16;
  static const int _headerLen = 4 + 1 + 4 + _saltLen + _nonceLen; // 37 bytes

  static bool isEncryptedArchive(Uint8List bytes) =>
      bytes.length >= 5 &&
      bytes[0] == magicBytes[0] &&
      bytes[1] == magicBytes[1] &&
      bytes[2] == magicBytes[2] &&
      bytes[3] == magicBytes[3];

  static Future<Uint8List> encrypt(
    String plainJson,
    String passphrase, {
    int iterations = defaultIterations,
  }) => Isolate.run(
    () => encryptDirect(plainJson, passphrase, iterations: iterations),
  );

  /// Encrypts [plainJson] on the caller's isolate (for coalescing JSON encode,
  /// privacy scrub, UTF-8 encode, and AES-GCM inside one `Isolate.run`).
  static Future<Uint8List> encryptDirect(
    String plainJson,
    String passphrase, {
    int iterations = defaultIterations,
  }) async {
    if (passphrase.length < minPassphraseLength) {
      throw const BackupException(
        BackupErrorCode.invalidFormat,
        'Passphrase must be at least 8 characters.',
      );
    }
    final plainBytes = Uint8List.fromList(utf8.encode(plainJson));
    final rand = Random.secure();
    final salt = Uint8List.fromList(List.generate(_saltLen, (_) => rand.nextInt(256)));
    final nonce = Uint8List.fromList(List.generate(_nonceLen, (_) => rand.nextInt(256)));

    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    final key = await pbkdf2.deriveKeyFromPassword(password: passphrase, nonce: salt);
    final aes = AesGcm.with256bits();
    final aad = _buildHeaderPrefix(archiveVersion, iterations, salt, nonce);
    final box = await aes.encrypt(plainBytes, secretKey: key, nonce: nonce, aad: aad);
    final out = BytesBuilder(copy: false)
      ..add(aad)
      ..add(box.cipherText)
      ..add(box.mac.bytes);
    return out.toBytes();
  }

  static Future<String> decrypt(Uint8List bytes, String passphrase) =>
      Isolate.run(() => decryptDirect(bytes, passphrase));

  /// Decrypts [bytes] on the caller's isolate (for coalescing decrypt, UTF-8
  /// decode, and JSON parsing inside one `Isolate.run`).
  static Future<String> decryptDirect(Uint8List bytes, String passphrase) async {
    if (!isEncryptedArchive(bytes) || bytes.length < _headerLen + _macLen) {
      throw const BackupException(
        BackupErrorCode.authOrCorrupt,
        'Incorrect passphrase or corrupted backup file.',
      );
    }
    final ver = bytes[4];
    if (ver < 1) {
      throw const BackupException(
        BackupErrorCode.authOrCorrupt,
        'Incorrect passphrase or corrupted backup file.',
      );
    }
    if (ver > archiveVersion) {
      throw const BackupException(
        BackupErrorCode.unsupportedVersion,
        'This backup was created by a newer version of QuizRadar. Update the app to restore it.',
      );
    }
    final iterations = ByteData.sublistView(bytes, 5, 9).getUint32(0, Endian.big);
    if (iterations < 1000 || iterations > 2000000) {
      throw const BackupException(
        BackupErrorCode.authOrCorrupt,
        'Incorrect passphrase or corrupted backup file.',
      );
    }
    final salt = Uint8List.sublistView(bytes, 9, 9 + _saltLen);
    final nonce = Uint8List.sublistView(bytes, 9 + _saltLen, _headerLen);
    final cipherText = Uint8List.sublistView(bytes, _headerLen, bytes.length - _macLen);
    final macBytes = Uint8List.sublistView(bytes, bytes.length - _macLen);
    final aad = Uint8List.sublistView(bytes, 0, _headerLen);

    try {
      final pbkdf2 = Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: iterations,
        bits: 256,
      );
      final key = await pbkdf2.deriveKeyFromPassword(password: passphrase, nonce: salt);
      final aes = AesGcm.with256bits();
      final clear = await aes.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes)),
        secretKey: key,
        aad: aad,
      );
      return utf8.decode(clear);
    } catch (_) {
      throw const BackupException(
        BackupErrorCode.authOrCorrupt,
        'Incorrect passphrase or corrupted backup file.',
      );
    }
  }

  static Uint8List _buildHeaderPrefix(int ver, int iterations, Uint8List salt, Uint8List nonce) {
    final hdr = Uint8List(_headerLen);
    hdr.setRange(0, 4, magicBytes);
    hdr[4] = ver;
    ByteData.sublistView(hdr, 5, 9).setUint32(0, iterations, Endian.big);
    hdr.setRange(9, 9 + _saltLen, salt);
    hdr.setRange(9 + _saltLen, _headerLen, nonce);
    return hdr;
  }
}
