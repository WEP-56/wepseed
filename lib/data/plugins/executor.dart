import '../rss/rss_refresh_config.dart';
import 'manifest.dart';
import 'scheduler.dart';
import 'transport.dart';

abstract interface class PluginBrowser {
  bool get minimized;
  Future<PluginHttpResult> load(
    PluginManifest manifest,
    PluginRequest request,
    Uri url, {
    required bool interactive,
    required Future<bool> Function() authorize,
    required PluginScheduler scheduler,
    required RssRefreshMode mode,
    String? taskKey,
  });
}
