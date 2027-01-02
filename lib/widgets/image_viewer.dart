import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models/models.dart';
import 'app_network_image.dart';

/// 全屏看图：黑底、双指缩放 / 拖动、双击放大或还原、单击退出。
///
/// 手机与桌面共用：Windows 上鼠标拖动平移、滚轮缩放、双击放大。
/// 单击规则：未放大时单击关闭；已放大时单击先还原，避免误触退出。
///
/// [source] 非空且为插件源时，图片走 [AppNetworkImage] 的受控加载链路
/// （守卫校验 + 内存缓存），绝不把插件 URL 交给无校验的 HTTP 客户端
/// 或持久化网络缓存。
Future<void> showImageViewer(
  BuildContext context, {
  required String url,
  FeedSource? source,
}) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black,
      barrierDismissible: false,
      transitionDuration: const Duration(milliseconds: 180),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (_, _, _) => _ImageViewer(url: url, source: source),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

class _ImageViewer extends StatefulWidget {
  const _ImageViewer({required this.url, this.source});

  final String url;
  final FeedSource? source;

  @override
  State<_ImageViewer> createState() => _ImageViewerState();
}

class _ImageViewerState extends State<_ImageViewer>
    with SingleTickerProviderStateMixin {
  static const double _zoomScale = 2.5;

  final TransformationController _transform = TransformationController();
  late final AnimationController _anim;
  Animation<Matrix4>? _zoomTween;
  Offset _doubleTapAt = Offset.zero;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        final tween = _zoomTween;
        if (tween != null) _transform.value = tween.value;
      });
  }

  @override
  void dispose() {
    _anim.dispose();
    _transform.dispose();
    super.dispose();
  }

  bool get _isZoomed => _transform.value.getMaxScaleOnAxis() > 1.05;

  void _close() => Navigator.of(context).maybePop();

  void _handleTap() {
    if (_isZoomed) {
      _animateTo(Matrix4.identity());
    } else {
      _close();
    }
  }

  void _handleDoubleTap() {
    if (_isZoomed) {
      _animateTo(Matrix4.identity());
      return;
    }
    // 以双击点为中心放大，保持该点不动。
    const s = _zoomScale;
    final p = _doubleTapAt;
    final target = Matrix4.identity()
      ..setEntry(0, 0, s)
      ..setEntry(1, 1, s)
      ..setEntry(0, 3, -(s - 1) * p.dx)
      ..setEntry(1, 3, -(s - 1) * p.dy);
    _animateTo(target);
  }

  void _animateTo(Matrix4 target) {
    _zoomTween = Matrix4Tween(
      begin: _transform.value,
      end: target,
    ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic));
    _anim.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _handleTap,
                onDoubleTapDown: (d) => _doubleTapAt = d.localPosition,
                onDoubleTap: _handleDoubleTap,
                child: InteractiveViewer(
                  transformationController: _transform,
                  minScale: 1,
                  maxScale: 5,
                  panEnabled: true,
                  scaleEnabled: true,
                  child: SizedBox.expand(
                    child: Center(
                      child:
                          widget.source?.kind == 'plugin'
                              // 插件图：交给受控加载链路，全屏与原图同链路。
                              ? AppNetworkImage(
                                url: widget.url,
                                source: widget.source,
                                fit: BoxFit.contain,
                              )
                              : CachedNetworkImage(
                                imageUrl: widget.url,
                                fit: BoxFit.contain,
                                placeholder: (_, _) => const SizedBox(
                                  width: 28,
                                  height: 28,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white54,
                                  ),
                                ),
                                errorWidget: (_, _, _) => const Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.broken_image_outlined,
                                      color: Colors.white54,
                                      size: 36,
                                    ),
                                    SizedBox(height: 8),
                                    Text(
                                      '图片加载失败',
                                      style: TextStyle(
                                        color: Colors.white54,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: top + 8,
              right: 8,
              child: IconButton(
                tooltip: '关闭',
                onPressed: _close,
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black.withValues(alpha: 0.35),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
