import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// Copies picker cache files into durable app-private storage before persisting
/// their paths in the profile or debt-person records.
class ImageStorage {
  ImageStorage._();

  static const _rootFolder = 'financeflow_media';

  static Future<String> persist(
    String sourcePath, {
    required String folder,
  }) async {
    if (sourcePath.trim().isEmpty) {
      throw ArgumentError.value(sourcePath, 'sourcePath', 'Must not be empty');
    }

    final source = File(sourcePath);
    if (!await source.exists()) {
      throw FileSystemException('Selected image is no longer available', sourcePath);
    }

    final documents = await getApplicationDocumentsDirectory();
    final managedRoot = p.normalize(p.join(documents.path, _rootFolder));
    final normalizedSource = p.normalize(source.absolute.path);
    if (p.isWithin(managedRoot, normalizedSource)) return normalizedSource;

    final targetDirectory = Directory(p.join(managedRoot, folder));
    await targetDirectory.create(recursive: true);
    final extension = p.extension(source.path).isEmpty
        ? '.jpg'
        : p.extension(source.path);
    final targetPath = p.join(
      targetDirectory.path,
      '${const Uuid().v4()}$extension',
    );
    final copied = await source.copy(targetPath);
    if (!await copied.exists() || await copied.length() == 0) {
      throw FileSystemException('Could not persist selected image', targetPath);
    }
    return copied.path;
  }
}
