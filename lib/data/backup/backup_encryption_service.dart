import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

/// Password-based encryption for portable FinanceFlow backup files.
///
/// The password is never persisted by this class. Callers must obtain it from
/// the user for portable backups and must not log it.
class BackupEncryptionService {
  static const int formatVersion = 1;
  static const int _saltLength = 16;
  static const int _nonceLength = 12;
  static const int _keyBits = 256;
  static const int _iterations = 310000;

  static const String _format = 'financeflow-encrypted-backup';
  static const String _algorithm = 'AES-256-GCM';
  static const String _kdf = 'PBKDF2-HMAC-SHA256';

  final Random _random;
  BackupEncryptionService({Random? random}) : _random = random ?? Random.secure();

  Future<String> encrypt(String plaintext, String password) async {
    _validatePassword(password);
    final salt = _randomBytes(_saltLength);
    final nonce = _randomBytes(_nonceLength);
    final key = await _deriveKey(password, salt);
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode(plaintext),
      secretKey: key,
      nonce: nonce,
      aad: utf8.encode('$_format:$formatVersion'),
    );
    return jsonEncode({
      'format': _format,
      'version': formatVersion,
      'algorithm': _algorithm,
      'kdf': _kdf,
      'iterations': _iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'ciphertext': base64Encode(box.cipherText),
      'tag': base64Encode(box.mac.bytes),
    });
  }

  Future<String> decrypt(String envelope, String password) async {
    _validatePassword(password);
    try {
      final decoded = jsonDecode(envelope);
      if (decoded is! Map<String, dynamic> ||
          decoded['format'] != _format ||
          decoded['version'] != formatVersion ||
          decoded['algorithm'] != _algorithm ||
          decoded['kdf'] != _kdf ||
          decoded['iterations'] != _iterations) {
        throw const FormatException('Unsupported encrypted backup');
      }
      final salt = _decodeField(decoded, 'salt', _saltLength);
      final nonce = _decodeField(decoded, 'nonce', _nonceLength);
      final ciphertext = _decodeField(decoded, 'ciphertext');
      final tag = _decodeField(decoded, 'tag', 16);
      final key = await _deriveKey(password, salt);
      final clear = await AesGcm.with256bits().decrypt(
        SecretBox(ciphertext, nonce: nonce, mac: Mac(tag)),
        secretKey: key,
        aad: utf8.encode('$_format:$formatVersion'),
      );
      return utf8.decode(clear);
    } on BackupDecryptionException {
      rethrow;
    } catch (_) {
      // Keep malformed-file and authentication failures indistinguishable.
      throw BackupDecryptionException();
    }
  }

  Future<SecretKey> _deriveKey(String password, List<int> salt) {
    return Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: _iterations,
      bits: _keyBits,
    ).deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );
  }

  List<int> _randomBytes(int length) =>
      List<int>.generate(length, (_) => _random.nextInt(256), growable: false);

  static List<int> _decodeField(
    Map<String, dynamic> map,
    String name, [
    int? expectedLength,
  ]) {
    final value = map[name];
    if (value is! String || value.isEmpty) throw const FormatException('field');
    final bytes = base64Decode(value);
    if (expectedLength != null && bytes.length != expectedLength) {
      throw const FormatException('field length');
    }
    return bytes;
  }

  static void _validatePassword(String password) {
    if (password.length < 8) {
      throw ArgumentError.value(password.length, 'password.length',
          'Backup password must contain at least 8 characters.');
    }
  }
}

class BackupDecryptionException implements Exception {
  const BackupDecryptionException();
  @override
  String toString() => 'BackupDecryptionException';
}
