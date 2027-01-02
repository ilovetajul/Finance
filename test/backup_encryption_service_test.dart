import 'dart:convert';

import 'package:financeflow/data/backup/backup_encryption_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BackupEncryptionService', () {
    const password = 'correct-horse-battery';
    late BackupEncryptionService service;

    setUp(() => service = BackupEncryptionService());

    test('encrypts and decrypts a payload without exposing plaintext', () async {
      const plaintext = '{"backupVersion":2,"transactions":[]}';
      final encrypted = await service.encrypt(plaintext, password);
      expect(encrypted, isNot(contains(plaintext)));
      final envelope = jsonDecode(encrypted) as Map<String, dynamic>;
      expect(envelope['format'], 'financeflow-encrypted-backup');
      expect(envelope['version'], 1);
      expect(envelope['algorithm'], 'AES-256-GCM');
      expect(await service.decrypt(encrypted, password), plaintext);
    });

    test('uses a fresh salt and nonce for each backup', () async {
      final first = jsonDecode(await service.encrypt('same payload', password));
      final second = jsonDecode(await service.encrypt('same payload', password));
      expect(first['salt'], isNot(second['salt']));
      expect(first['nonce'], isNot(second['nonce']));
      expect(first['ciphertext'], isNot(second['ciphertext']));
    });

    test('rejects a wrong password', () async {
      final encrypted = await service.encrypt('private data', password);
      await expectLater(
        service.decrypt(encrypted, 'another-password'),
        throwsA(isA<BackupDecryptionException>()),
      );
    });

    test('rejects tampered ciphertext', () async {
      final envelope = jsonDecode(await service.encrypt('private data', password))
          as Map<String, dynamic>;
      final bytes = base64Decode(envelope['ciphertext'] as String);
      bytes[0] ^= 1;
      envelope['ciphertext'] = base64Encode(bytes);
      await expectLater(
        service.decrypt(jsonEncode(envelope), password),
        throwsA(isA<BackupDecryptionException>()),
      );
    });

    test('rejects malformed envelope', () async {
      await expectLater(
        service.decrypt('{"format":"financeflow-encrypted-backup"}', password),
        throwsA(isA<BackupDecryptionException>()),
      );
    });

    test('requires a sufficiently long password', () async {
      await expectLater(
        service.encrypt('private data', 'short'),
        throwsArgumentError,
      );
    });
  });
}
