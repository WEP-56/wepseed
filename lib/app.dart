import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:floating/floating.dart';

import 'core/theme/app_theme.dart';
import 'core/background/background_refresh_service.dart';
import 'core/background/notification_service.dart';
import 'core/ui/app_toast.dart';
import 'data/models/models.dart';
import 'providers/feed_providers.dart';
import 'data/rss/rss_refresh_config.dart';
import 'providers/comment_providers.dart';
import 'providers/settings_provider.dart';
import 'features/media/media_player_widgets.dart';
import 'router/app_router.dart';

/// 通知 / Toast 深链：push 到现有栈上，避免 go 清栈后返回直接回桌面。
void _openDeepLink(GoRouter router, String route) {
  final target = Uri.parse(route);
  final current = router.state.uri;
  if (current.path == target.path && current.query == target.query) {
    return;
  }
  router.push(route);
}

class WepseedApp extends ConsumerStatefulWidget {
  const WepseedApp({super.key});

  @override
  ConsumerState<WepseedApp> createState() => _WepseedAppState();
}

class _WepseedAppState extends ConsumerState<WepseedApp> {
  Timer? _refreshTimer;
  int? _interval;
  bool _refreshing = false;

  void _scheduleDesktop(int minutes) {
    if (!Platform.isWindows || minutes == _interval) return;
    final initial = _interval == null;
    _interval = minutes;
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(
      Duration(minutes: minutes.clamp(1, 1440)),
      (_) => _refreshDesktop(),
    );
    if (initial) scheduleMicrotask(_refreshDesktop);
  }

  Future<void> _refreshDesktop() async {
    if (!mounted || _refreshing) return;
    _refreshing = true;
    try {
      await ref
          .read(feedActionsProvider)
          .refreshAll(mode: RssRefreshMode.background);
    } catch (error) {
      debugPrint('Desktop refresh failed: ${error.runtimeType}');
    } finally {
      _refreshing = false;
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  var _commentJobsRecovered = false;

  void _maybeRecoverCommentJobs() {
    if (_commentJobsRecovered) return;
    _commentJobsRecovered = true;
    unawaited(ref.read(commentControllerProvider).recoverPendingJobs());
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(settingsProvider);
    final settings = settingsAsync.value ?? const AppSettings();
    final router = ref.watch(goRouterProvider);

    // D-task: one-shot resume of open comment jobs after cold start.
    ref.listen(settingsProvider, (previous, next) {
      if (next.hasValue) _maybeRecoverCommentJobs();
      final s = next.value;
      if (s != null && s != previous?.value) {
        unawaited(BackgroundRefreshService.configure(s));
      }
    });
    if (settingsAsync.hasValue) {
      _scheduleDesktop(settings.refreshMinutes);
      _maybeRecoverCommentJobs();
    }

    ref.listen(notificationRouteProvider, (previous, next) {
      final route = next.value;
      if (route == null) return;
      // push 保留下层栈；go 会整栈替换成仅详情，返回直接出应用。
      // 同 path 去重在 _openDeepLink；勿用 previous?.value（Stream 可能连发同文）。
      _openDeepLink(router, route);
    });

    ref.listen(commentActivityProvider, (previous, next) {
      for (final entry in next.entries) {
        final activity = entry.value;
        final event = activity.lastEvent;
        final previousEvent = previous?[entry.key]?.lastEvent;
        if (event == null ||
            event.id == previousEvent?.id ||
            activity.isViewing) {
          continue;
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          showAppToast(
            event.message,
            messenger: appMessengerKey.currentState,
            action: event.type == CommentActivityEventType.failed
                ? null
                : SnackBarAction(
                    label: '查看',
                    onPressed: () => _openDeepLink(
                      router,
                      '/article/${Uri.encodeComponent(entry.key)}?comments=1',
                    ),
                  ),
          );
        });
      }
    });

    return MaterialApp.router(
      title: 'wepseed',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: appMessengerKey,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: settings.themeMode,
      routerConfig: router,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final content = child ?? const SizedBox.shrink();
        return MediaQuery(
          data: media.copyWith(
            textScaler: TextScaler.linear(settings.fontScale),
          ),
          child: Platform.isAndroid
              ? PiPSwitcher(
                  childWhenDisabled: content,
                  childWhenEnabled: const PipVideoSurface(),
                )
              : content,
        );
      },
    );
  }
}
