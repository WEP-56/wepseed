import 'package:cached_network_image/cached_network_image.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/models/models.dart';
import 'package:wepseed/features/new/article_body.dart';
import 'package:wepseed/providers/core_providers.dart';
import 'package:wepseed/widgets/app_network_image.dart';
import 'package:wepseed/widgets/image_viewer.dart';

const _img = 'https://example.com/photo.png';

Widget _host({required Widget child}) =>
    MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('点击打开全屏看图，单击未放大时关闭', (tester) async {
    await tester.pumpWidget(
      _host(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showImageViewer(context, url: _img),
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byType(InteractiveViewer), findsOneWidget);

    await tester.tapAt(tester.getCenter(find.byType(InteractiveViewer)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(InteractiveViewer), findsNothing);
  });

  testWidgets('双击放大，放大后单击先还原再单击才关闭', (tester) async {
    await tester.pumpWidget(
      _host(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showImageViewer(context, url: _img),
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    final viewer = find.byType(InteractiveViewer);
    final center = tester.getCenter(viewer);

    // 双击：在 kDoubleTapTimeout 内连点两次。
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    double scale() => tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!
        .value
        .getMaxScaleOnAxis();

    expect(scale(), greaterThan(1.5));

    // 放大状态下单击：先还原到 1x，不关闭。
    // （双击计时器过期后单击才生效，再等还原动画跑完）
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 320));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(scale(), closeTo(1.0, 0.01));

    // 未放大时单击：关闭。
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 320));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(InteractiveViewer), findsNothing);
  });

  testWidgets('正文里的图片可点开全屏看图', (tester) async {
    final article = Article(
      id: 'a1',
      source: const FeedSource(id: 'f1', name: '源', domain: 'example.com'),
      title: '带图的文章',
      summary: '',
      body: '',
      publishedAt: DateTime(2026, 12, 23),
      contentHtml: '<p>正文</p><img src="$_img">',
    );

    await tester.pumpWidget(
      _host(
        child: SingleChildScrollView(child: ArticleBody(article: article)),
      ),
    );
    await tester.pump();

    final image = find.byType(Image);
    expect(image, findsWidgets);

    await tester.tap(image.first, warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byType(InteractiveViewer), findsOneWidget);
  });

  testWidgets('插件源的图在全屏里走受控加载链路', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: _host(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => showImageViewer(
                context,
                url: _img,
                source: const FeedSource(
                  id: 'f1',
                  name: '插件源',
                  domain: 'example.org',
                  kind: 'plugin',
                  pluginId: 'org.example.fixture',
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byType(InteractiveViewer), findsOneWidget);
    // 插件 URL 不进无校验的 CachedNetworkImage，而是走 AppNetworkImage
    // 的守卫加载（守卫拒绝时回落到占位块，不发起裸网络请求）。
    expect(find.byType(AppNetworkImage), findsOneWidget);
    expect(find.byType(CachedNetworkImage), findsNothing);
  });
}
