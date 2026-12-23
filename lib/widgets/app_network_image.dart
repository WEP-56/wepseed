import 'package:cached_network_image/cached_network_image.dart';
import 'package:drift/drift.dart' hide Column, Table;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../data/db/app_database.dart';
import '../data/models/models.dart';
import '../data/plugins/manifest.dart';
import '../data/plugins/transport.dart';
import '../providers/core_providers.dart';

/// Cached network image with theme-aware placeholders (lists + detail cover).
class AppNetworkImage extends StatelessWidget {
  const AppNetworkImage({
    super.key,
    required this.url,
    this.source,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.borderRadius,
  });

  final String url;
  final FeedSource? source;
  final BoxFit fit;
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final placeholderColor = isDark ? AppColors.inkSoft : AppColors.wash;

    Widget image = source?.kind == 'plugin'
        ? _GuardedPluginImage(
            url: url,
            source: source!,
            fit: fit,
            width: width,
            height: height,
            placeholderColor: placeholderColor,
          )
        : CachedNetworkImage(
            imageUrl: url,
            fit: fit,
            width: width,
            height: height,
            fadeInDuration: const Duration(milliseconds: 180),
            placeholder: (_, _) => ColoredBox(color: placeholderColor),
            errorWidget: (_, _, _) => ColoredBox(
              color: placeholderColor,
              child: Icon(
                Icons.broken_image_outlined,
                size: 28,
                color: isDark
                    ? AppColors.textTertiaryDark
                    : AppColors.textTertiaryLight,
              ),
            ),
          );

    if (borderRadius != null) {
      image = ClipRRect(borderRadius: borderRadius!, child: image);
    }
    return image;
  }
}

/// Read only enabled, locally accepted plugin scope. Cache a small number of
/// successful encoded images in memory; no unchecked HTTP client or persistent
/// network cache may receive a plugin URL.
final _pluginImageLoaderProvider = Provider<_PluginImageLoader>(
  (ref) => _PluginImageLoader(ref.watch(databaseProvider)),
);

class _PluginImageLoader {
  _PluginImageLoader(this.db) : transport = PluginTransport(db);
  final AppDatabase db;
  final PluginTransport transport;
  final _cache = <(String, String, String), Uint8List>{};
  final _pending = <(String, String, String), Future<Uint8List?>>{};
  var _cacheBytes = 0;
  static const _maxCacheBytes = 8 * 1024 * 1024;
  static const _maxItems = 12;
  static const _maxPending = 6;

  Future<Uint8List?> load(FeedSource source, String url) async {
    if (source.pluginId == null) return null;
    try {
      final id = source.pluginId!;
      final row = await (db.select(
        db.plugins,
      )..where((p) => p.id.equals(id))).getSingleOrNull();
      if (row == null || !row.enabled) return null;
      final manifest = PluginManifest.parse(row.manifestJson);
      final uri = Uri.tryParse(url);
      if (uri == null || !manifest.permits(uri)) return null;
      if (!await _sourceAllowsImage(source)) return null;
      final key = (id, row.version, uri.toString());
      final existing = _cache.remove(key);
      if (existing != null) {
        _cache[key] = existing;
        return existing;
      }
      final pending = _pending[key];
      if (pending != null) return await pending;
      while (_pending.length >= _maxPending) {
        await Future.any(_pending.values);
        final queued = _pending[key];
        if (queued != null) return await queued;
        if (_cache.containsKey(key)) return _cache[key];
      }
      final future = _fetch(key, manifest, uri, source);
      _pending[key] = future;
      try {
        return await future;
      } finally {
        _pending.remove(key);
      }
    } catch (_) {
      return null;
    }
  }

  Future<bool> _sourceAllowsImage(FeedSource source) async {
    final row = await (db.select(
      db.feeds,
    )..where((f) => f.id.equals(source.id))).getSingleOrNull();
    if (row == null ||
        row.kind != 'plugin' ||
        row.pluginId != source.pluginId ||
        {
          'missingPlugin',
          'needsApproval',
          'permissionPending',
        }.contains(row.runStatus)) {
      return false;
    }
    // Covers and inline images both come from the scoped article renderer.
    return true;
  }

  Future<Uint8List?> _fetch(
    (String, String, String) key,
    PluginManifest manifest,
    Uri uri,
    FeedSource source,
  ) async {
    try {
      final response = await transport.get(
        uri,
        allowedOrigins: manifest.origins.toSet(),
        maxBytes: 2 * 1024 * 1024,
        timeout: const Duration(seconds: 15),
        format: 'image',
        authorize: () async {
          final row = await (db.select(
            db.plugins,
          )..where((p) => p.id.equals(key.$1))).getSingleOrNull();
          return row != null &&
              row.enabled &&
              row.version == key.$2 &&
              row.manifestJson == manifest.rawJson &&
              await _sourceAllowsImage(source);
        },
      );
      final bytes = response.bytes;
      if (bytes == null || bytes.isEmpty) return null;
      final row = await (db.select(
        db.plugins,
      )..where((p) => p.id.equals(key.$1))).getSingleOrNull();
      if (row == null ||
          !row.enabled ||
          row.version != key.$2 ||
          row.manifestJson != manifest.rawJson ||
          !await _sourceAllowsImage(source)) {
        return null;
      }
      while (_cache.isNotEmpty &&
          (_cache.length >= _maxItems ||
              _cacheBytes + bytes.length > _maxCacheBytes)) {
        _cacheBytes -= _cache.remove(_cache.keys.first)!.length;
      }
      if (bytes.length <= _maxCacheBytes) {
        _cache[key] = bytes;
        _cacheBytes += bytes.length;
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }
}

class _GuardedPluginImage extends ConsumerStatefulWidget {
  const _GuardedPluginImage({
    required this.url,
    required this.source,
    required this.fit,
    required this.width,
    required this.height,
    required this.placeholderColor,
  });
  final String url;
  final FeedSource source;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Color placeholderColor;

  @override
  ConsumerState<_GuardedPluginImage> createState() =>
      _GuardedPluginImageState();
}

class _GuardedPluginImageState extends ConsumerState<_GuardedPluginImage> {
  late Future<Uint8List?> _future;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _GuardedPluginImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.source.id != widget.source.id ||
        oldWidget.source.pluginId != widget.source.pluginId) {
      _load();
    }
  }

  void _load() {
    _future = ref
        .read(_pluginImageLoaderProvider)
        .load(widget.source, widget.url);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) {
          return SizedBox(
            width: widget.width,
            height: widget.height,
            child: ColoredBox(color: widget.placeholderColor),
          );
        }
        return Image(
          image: ResizeImage(
            MemoryImage(bytes),
            width: 1024,
            height: 1024,
            policy: ResizeImagePolicy.fit,
            allowUpscaling: false,
          ),
          fit: widget.fit,
          width: widget.width,
          height: widget.height,
          errorBuilder: (_, _, _) => ColoredBox(color: widget.placeholderColor),
        );
      },
    );
  }
}
