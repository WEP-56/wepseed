import 'radar_probe.dart';

/// User-facing wording for a radar probe result.
///
/// A bare status code ("HTTP 503") says nothing actionable: on a public RSSHub
/// instance it usually means *that route* needs instance configuration while
/// the instance itself is healthy. Keeping this pure makes the wording
/// testable without a network or a widget tree.
String radarProbeMessage(
  RadarProbeResult result, {
  bool requireConfig = false,
}) {
  if (result.ok) return result.message;

  final detail = result.statusCode != null
      ? 'HTTP ${result.statusCode}'
      : result.message;

  switch (result.instanceStatus) {
    case RadarInstanceStatus.online:
      final hint = requireConfig
          ? '；此路由需要实例配置（如登录态），公共实例通常不可用'
          : '；该实例不提供此路由，可换一个实例再试';
      return '实例在线，但此路由不可用（$detail）$hint';
    case RadarInstanceStatus.offline:
      return '实例不可用，换一个实例再试（$detail）';
    case RadarInstanceStatus.notChecked:
      return result.message;
  }
}
