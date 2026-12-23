import 'dart:io';
import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart';
import 'package:floating/floating.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:video_player/video_player.dart';

import '../data/models/models.dart';
import '../data/plugins/media_access.dart';
import '../data/plugins/transport.dart';
import 'core_providers.dart';

final mediaSessionProvider =
    NotifierProvider<MediaSessionController, MediaSessionState>(
      MediaSessionController.new,
    );

class MediaSessionState {
  const MediaSessionState({
    this.article,
    this.position = Duration.zero,
    this.duration,
    this.playing = false,
    this.loading = false,
    this.speed = 1,
    this.error,
    this.sourceQueue = false,
  });
  final Article? article;
  final Duration position;
  final Duration? duration;
  final bool playing, loading, sourceQueue;
  final double speed;
  final String? error;
  bool get hasSession => article != null;
  bool get isAudio => article?.mediaType == ArticleMediaType.audio;
  bool get isVideo => article?.mediaType == ArticleMediaType.video;
  MediaSessionState copyWith({
    Article? article,
    Duration? position,
    Duration? duration,
    bool? playing,
    bool? loading,
    double? speed,
    String? error,
    bool? sourceQueue,
    bool clearArticle = false,
    bool clearDuration = false,
    bool clearError = false,
  }) {
    return MediaSessionState(
      article: clearArticle ? null : (article ?? this.article),
      position: position ?? this.position,
      duration: clearDuration ? null : (duration ?? this.duration),
      playing: playing ?? this.playing,
      loading: loading ?? this.loading,
      speed: speed ?? this.speed,
      error: clearError ? null : (error ?? this.error),
      sourceQueue: sourceQueue ?? this.sourceQueue,
    );
  }
}

class MediaSessionController extends Notifier<MediaSessionState> {
  final AudioPlayer _audio = AudioPlayer();
  final Floating _floating = Floating();
  VideoPlayerController? _video;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  final _permissionWatches = <StreamSubscription<dynamic>>[];
  PluginMediaAccess? _pluginAccess;
  PluginMediaStream? _stream;
  var _transition = Future<void>.value();
  var _epoch = 0;
  bool _disposed = false, _audioReady = false, _advancing = false;
  List<String> _queue = [];
  String? _queueFeed;
  VideoPlayerController? get videoController => _video;

  bool _current(int epoch) => !_disposed && epoch == _epoch;
  Future<void> _enqueue(Future<void> Function() operation) {
    final next = _transition.then((_) => operation());
    _transition = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  @override
  MediaSessionState build() {
    _subscriptions.add(
      _audio.positionStream.listen((position) {
        if (!_disposed && _audioReady && state.isAudio) {
          state = state.copyWith(position: position);
        }
      }),
    );
    _subscriptions.add(
      _audio.durationStream.listen((duration) {
        if (!_disposed && _audioReady && state.isAudio) {
          state = duration == null
              ? state.copyWith(clearDuration: true)
              : state.copyWith(duration: duration);
        }
      }),
    );
    _subscriptions.add(
      _audio.playerStateStream.listen((playerState) {
        if (_disposed || !_audioReady || !state.isAudio) return;
        final processing = playerState.processingState;
        final done = processing == ProcessingState.completed;
        state = state.copyWith(
          playing: playerState.playing && !done,
          loading:
              processing == ProcessingState.loading ||
              processing == ProcessingState.buffering,
        );
        if (done && state.sourceQueue && !_advancing) {
          _advancing = true;
          unawaited(_advance(_epoch));
        }
      }),
    );
    ref.onDispose(() {
      _disposed = true;
      _epoch++;
      unawaited(_stream?.dispose());
      _queue = [];
      _queueFeed = null;
      for (final s in _subscriptions) {
        unawaited(s.cancel());
      }
      unawaited(
        _enqueue(() async {
          await _releaseCurrent();
          await _audio.dispose();
        }),
      );
    });
    return const MediaSessionState();
  }

  /// Queue mode is an explicit user action and limited to the same source.
  Future<void> toggleSourceQueue(Article article) async {
    if (article.source.kind != 'plugin' ||
        article.mediaType != ArticleMediaType.audio) {
      return;
    }
    if (state.article?.id == article.id && state.sourceQueue) {
      _queue = [];
      _queueFeed = null;
      state = state.copyWith(sourceQueue: false);
      return;
    }
    await open(article, playSourceQueue: true);
  }

  Future<void> open(
    Article article, {
    bool autoplay = true,
    bool playSourceQueue = false,
  }) async {
    if (_disposed) return;
    if (state.article?.id == article.id && state.error == null) {
      if (playSourceQueue) await _setQueue(article);
      if (autoplay && !state.playing && !state.loading) await play();
      return;
    }
    _queue = [];
    _queueFeed = null;
    await _begin(article, autoplay: autoplay, initializeQueue: playSourceQueue);
  }

  Future<void> _begin(
    Article article, {
    required bool autoplay,
    bool initializeQueue = false,
  }) {
    final epoch = ++_epoch;
    unawaited(_stream?.dispose());
    return _enqueue(() async {
      if (!_current(epoch)) return;
      await _releaseCurrent();
      if (!_current(epoch)) return;
      if (!article.hasPlayableMedia) {
        state = MediaSessionState(article: article, error: '未找到可播放的媒体文件');
        return;
      }
      state = MediaSessionState(
        article: article,
        loading: true,
        sourceQueue: _queueFeed == article.source.id,
        duration: article.durationSeconds == null
            ? null
            : Duration(seconds: article.durationSeconds!),
      );
      try {
        if (article.source.kind == 'plugin') {
          final access = await PluginMediaAccess.authorize(
            ref.read(databaseProvider),
            article,
          );
          if (!_current(epoch)) return;
          _pluginAccess = access;
          _permissionWatches.addAll(
            access.watchRevocation(() => _revoke(epoch)),
          );
          final local = await PluginMediaStream.open(access);
          if (!_current(epoch)) {
            await local.dispose();
            return;
          }
          _stream = local;
          if (!await access.stillAuthorized()) {
            throw const PluginFailure(PluginFailureKind.stale, '媒体授权已变化');
          }
        }
        if (!_current(epoch)) return;
        if (initializeQueue) await _setQueue(article);
        if (!_current(epoch)) return;
        if (article.mediaType == ArticleMediaType.audio) {
          await _openAudio(article, autoplay: autoplay, epoch: epoch);
        } else {
          await _openVideo(article, autoplay: autoplay, epoch: epoch);
        }
      } catch (e) {
        if (!_current(epoch)) return;
        await _releaseCurrent();
        if (!_current(epoch)) return;
        _queue = [];
        _queueFeed = null;
        state = state.copyWith(
          playing: false,
          loading: false,
          sourceQueue: false,
          error: e is PluginFailure ? e.message : '媒体加载失败，可尝试外部打开',
        );
      }
    });
  }

  void _revoke(int epoch) {
    if (!_current(epoch)) return;
    final article = state.article;
    unawaited(_stream?.dispose());
    final next = ++_epoch;
    _queue = [];
    _queueFeed = null;
    unawaited(
      _enqueue(() async {
        await _releaseCurrent();
        if (_current(next)) {
          state = MediaSessionState(article: article, error: '媒体授权已变化，播放已停止');
        }
      }),
    );
  }

  Future<void> _setQueue(Article article) async {
    if (_disposed ||
        article.source.kind != 'plugin' ||
        article.mediaType != ArticleMediaType.audio) {
      return;
    }
    final epoch = _epoch;
    final db = ref.read(databaseProvider);
    final current = await (db.select(
      db.articles,
    )..where((t) => t.id.equals(article.id))).getSingleOrNull();
    if (!_current(epoch) ||
        current == null ||
        current.feedId != article.source.id) {
      return;
    }
    final rows =
        await (db.select(db.articles)
              ..where(
                (t) =>
                    t.feedId.equals(current.feedId) &
                    t.mediaType.equals('audio') &
                    t.enclosureUrl.isNotNull() &
                    (t.publishedAt.isSmallerThanValue(current.publishedAt) |
                        (t.publishedAt.equals(current.publishedAt) &
                            t.id.isBiggerThanValue(current.id))),
              )
              ..orderBy([
                (t) => OrderingTerm.desc(t.publishedAt),
                (t) => OrderingTerm.asc(t.id),
              ])
              ..limit(30))
            .get();
    if (!_current(epoch)) return;
    _queue = rows.map((r) => r.id).toList();
    _queueFeed = article.source.id;
    state = state.copyWith(sourceQueue: true);
  }

  Future<void> _advance(int epoch) async {
    try {
      if (!_current(epoch) ||
          _queueFeed == null ||
          state.article?.source.id != _queueFeed) {
        return;
      }
      if (_pluginAccess != null && !await _pluginAccess!.stillAuthorized()) {
        _revoke(epoch);
        return;
      }
      while (_queue.isNotEmpty && _current(epoch)) {
        final id = _queue.removeAt(0);
        final next = await ref.read(articleRepositoryProvider).get(id);
        if (!_current(epoch)) return;
        if (next == null ||
            next.source.id != _queueFeed ||
            next.source.kind != 'plugin' ||
            next.mediaType != ArticleMediaType.audio ||
            !next.hasPlayableMedia) {
          continue;
        }
        await _begin(next, autoplay: true);
        return;
      }
      if (_current(epoch)) {
        _queueFeed = null;
        state = state.copyWith(sourceQueue: false, playing: false);
      }
    } catch (_) {
      if (_current(epoch)) {
        state = state.copyWith(sourceQueue: false, playing: false);
      }
    } finally {
      _advancing = false;
    }
  }

  Future<void> _openAudio(
    Article article, {
    required bool autoplay,
    required int epoch,
  }) async {
    final isPlugin = article.source.kind == 'plugin';
    final artUri = isPlugin ? null : Uri.tryParse(article.imageUrl ?? '');
    final tag = MediaItem(
      id: article.id,
      title: article.title,
      album: article.source.name,
      artUri: artUri?.hasScheme == true ? artUri : null,
      duration: article.durationSeconds == null
          ? null
          : Duration(seconds: article.durationSeconds!),
    );
    // Plugin URLs never enter the native player or its metadata.
    final source = isPlugin
        ? AudioSource.uri(_stream!.uri, tag: tag)
        : AudioSource.uri(Uri.parse(article.enclosureUrl!), tag: tag);
    await _audio.setAudioSource(source);
    if (!_current(epoch)) return;
    _audioReady = true;
    state = state.copyWith(
      duration: _audio.duration,
      loading: false,
      clearError: true,
    );
    if (autoplay) _playAudio(epoch);
  }

  void _playAudio(int epoch) {
    unawaited(
      _audio.play().catchError((Object _) {
        if (_current(epoch)) {
          state = state.copyWith(
            playing: false,
            loading: false,
            error: '音频播放失败，可尝试外部打开',
          );
        }
      }),
    );
  }

  Future<void> _openVideo(
    Article article, {
    required bool autoplay,
    required int epoch,
  }) async {
    final options = VideoPlayerOptions(mixWithOthers: false);
    final controller = article.source.kind == 'plugin'
        ? VideoPlayerController.networkUrl(
            _stream!.uri,
            videoPlayerOptions: options,
          )
        : VideoPlayerController.networkUrl(
            Uri.parse(article.enclosureUrl!),
            videoPlayerOptions: options,
          );
    _video = controller;
    await controller.initialize();
    if (!_current(epoch)) return;
    controller.addListener(_syncVideoState);
    state = state.copyWith(
      duration: controller.value.duration,
      loading: false,
      clearError: true,
    );
    if (autoplay) await controller.play();
    if (Platform.isAndroid && autoplay) unawaited(_prepareVideoPip());
  }

  void _syncVideoState() {
    final value = _video?.value;
    if (_disposed || value == null || !state.isVideo) return;
    state = state.copyWith(
      position: value.position,
      duration: value.duration,
      playing: value.isPlaying,
      loading: value.isBuffering,
      error: value.hasError ? '视频播放失败，可尝试外部打开' : null,
      clearError: !value.hasError,
    );
  }

  Future<void> play() async {
    if (_disposed || state.loading) return;
    final article = state.article;
    if (article == null) return;
    if (state.error != null) {
      await open(article);
      return;
    }
    final epoch = _epoch;
    if (_pluginAccess != null && !await _pluginAccess!.stillAuthorized()) {
      _revoke(epoch);
      return;
    }
    if (!_current(epoch)) return;
    if (state.isAudio && _audioReady) {
      if (_audio.processingState == ProcessingState.completed) {
        await _audio.seek(Duration.zero);
      }
      if (_current(epoch)) _playAudio(epoch);
    } else if (state.isVideo) {
      await _video?.play();
      unawaited(_prepareVideoPip());
    }
  }

  Future<void> pause() async {
    if (_disposed) return;
    if (state.isAudio) {
      await _audio.pause();
    } else {
      await _video?.pause();
      if (Platform.isAndroid) await _floating.cancelOnLeavePiP();
    }
  }

  Future<void> toggle() => state.playing ? pause() : play();
  Future<void> seek(Duration position) async {
    if (_disposed || state.loading) return;
    final maxMs = state.duration?.inMilliseconds ?? position.inMilliseconds;
    final clamped = Duration(
      milliseconds: position.inMilliseconds.clamp(0, maxMs),
    );
    if (state.isAudio && _audioReady) {
      await _audio.seek(clamped);
    } else if (state.isVideo) {
      await _video?.seekTo(clamped);
    }
  }

  Future<void> skip(Duration offset) => seek(state.position + offset);
  Future<void> setSpeed(double speed) async {
    final normalized = speed.clamp(0.8, 2.0);
    if (state.isAudio && _audioReady) await _audio.setSpeed(normalized);
    if (!_disposed) state = state.copyWith(speed: normalized);
  }

  Future<void> stop() {
    final epoch = ++_epoch;
    unawaited(_stream?.dispose());
    _queue = [];
    _queueFeed = null;
    return _enqueue(() async {
      await _releaseCurrent();
      if (_current(epoch)) state = const MediaSessionState();
    });
  }

  Future<void> _releaseCurrent() async {
    _audioReady = false;
    unawaited(_stream?.dispose());
    for (final watcher in _permissionWatches) {
      await watcher.cancel();
    }
    _permissionWatches.clear();
    _pluginAccess = null;
    try {
      await _audio.stop();
    } catch (_) {}
    if (_stream != null) {
      try {
        await _audio.clearAudioSources();
      } catch (_) {}
    }
    if (Platform.isAndroid) {
      try {
        await _floating.cancelOnLeavePiP();
      } catch (_) {}
    }
    try {
      await _disposeVideo();
    } catch (_) {}
    final file = _stream;
    _stream = null;
    await file?.dispose();
  }

  Future<void> _disposeVideo() async {
    final video = _video;
    _video = null;
    if (video == null) return;
    video.removeListener(_syncVideoState);
    await video.dispose();
  }

  Future<void> _prepareVideoPip() async {
    if (_disposed ||
        !Platform.isAndroid ||
        !state.isVideo ||
        _video?.value.isInitialized != true) {
      return;
    }
    try {
      if (await _floating.isPipAvailable) await _floating.enable(OnLeavePiP());
    } catch (_) {}
  }

  Future<bool> enterVideoPip() async {
    if (_disposed ||
        !Platform.isAndroid ||
        !state.isVideo ||
        _video?.value.isInitialized != true) {
      return false;
    }
    try {
      if (!await _floating.isPipAvailable) return false;
      await _floating.enable(ImmediatePiP());
      return true;
    } catch (_) {
      return false;
    }
  }
}
