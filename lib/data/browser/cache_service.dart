import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'download_service.dart';

/// Only discard known Flutter image disk-cache buckets. Never walk arbitrary
/// temp files, clear browser cookies, or touch downloads/playback files.
class CacheService {
  CacheService._();
  static final CacheService instance = CacheService._();

  static const _names = {
    'libCachedImageData',
    'libCachedImageDataKey',
    'flutter_cache_manager',
    'DefaultCacheManager',
  };

  Future<List<Directory>> _buckets() async {
    final result = <Directory>[];
    final seen = <String>{};
    Future<void> collect(Future<Directory> Function() resolve) async {
      try {
        final root = await resolve();
        for (final name in _names) {
          final path = '${root.path}${Platform.pathSeparator}$name';
          if (seen.add(path) &&
              await FileSystemEntity.type(path, followLinks: false) ==
                  FileSystemEntityType.directory) {
            result.add(Directory(path));
          }
        }
      } catch (_) {}
    }

    await collect(getTemporaryDirectory);
    await collect(getApplicationCacheDirectory);
    return result;
  }

  Future<int> measureBytes() async {
    var total = 0;
    final cutoff = DateTime.now().subtract(const Duration(hours: 24));
    for (final dir in await _buckets()) {
      try {
        await for (final entry in dir.list(
          recursive: true,
          followLinks: false,
        )) {
          if (entry is File) {
            try {
              final stat = await entry.stat();
              if (!stat.modified.isAfter(cutoff) &&
                  !stat.accessed.isAfter(cutoff)) {
                total += stat.size;
              }
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
    return total;
  }

  Future<String> measureLabel() async =>
      DownloadService.formatBytes(await measureBytes());

  /// Files recently written/accessed may be in use. Avoid touching them.
  /// Remove old image cache files only, not folders/junctions, and report
  /// actual bytes reclaimed instead of counting inaccessible files.
  Future<int> clearMediaCache() async {
    var released = 0;
    final cutoff = DateTime.now().subtract(const Duration(hours: 24));
    for (final dir in await _buckets()) {
      try {
        await for (final entry in dir.list(
          recursive: true,
          followLinks: false,
        )) {
          if (entry is! File) continue;
          try {
            final stat = await entry.stat();
            if (stat.modified.isAfter(cutoff) ||
                stat.accessed.isAfter(cutoff)) {
              continue;
            }
            await entry.delete();
            released += stat.size;
          } catch (_) {
            /* open/owned file retained */
          }
        }
      } catch (_) {}
    }
    return released;
  }
}
