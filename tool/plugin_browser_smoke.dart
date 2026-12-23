// Run with flutter run -d windows -t tool/plugin_browser_smoke.dart.
// Uses an in-memory library, a separate browser profile and a public JS fixture.
import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/plugins/manifest.dart';
import 'package:wepseed/data/plugins/registry.dart';
import 'package:wepseed/data/plugins/scheduler.dart';
import 'package:wepseed/data/rss/rss_refresh_config.dart';
import 'package:wepseed/data/repositories/drift_feed_repository.dart';
import 'package:wepseed/features/browser/plugin_browser.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterErrorDetails? firstError;
  FlutterError.onError = (details) {
    firstError ??= details;
    FlutterError.presentError(details);
  };
  runApp(
    MaterialApp(
      builder: (_, child) => PluginBrowserHost(child: child!),
      home: const Scaffold(body: Text('WebView smoke')),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    final db = AppDatabase(NativeDatabase.memory());
    final log = File('${Directory.systemTemp.path}/wepseed-browser-smoke.log');
    await log.writeAsString('Started');
    var code = 1;
    try {
      final manifest = PluginManifest.parse(r'''{
        "schemaVersion":1,"id":"org.example.wepseed-smoke","name":"JS fixture","version":"1.0.0",
        "origins":["https://quotes.toscrape.com"],
        "list":{"request":{"engine":"webview","url":"https://quotes.toscrape.com/js/","actions":[{"type":"waitFor","selector":".quote"},{"type":"scroll","distance":200}],"waitFor":{"selector":".quote .text","timeoutMs":20000}},
        "format":"html","items":".quote","fields":{"title":{"selector":".text"},"guid":{"selector":".text"},"contentHtml":{"selector":":scope","attr":"html"}}}
      }''');
      final repo = DriftFeedRepository(db, browser: pluginBrowser);
      await PluginRegistry(db).install(manifest, sourceType: 'paste');
      final preview = await repo.previewPlugin(manifest, {});
      final id = await repo.addPluginFeed(preview);
      await repo.refreshFeed(id);
      final rows = await db.select(db.articles).get();
      if (rows.isEmpty ||
          rows.length != preview.parsed.feed.items.length ||
          rows.any((r) => r.feedId != id || (r.contentHtml ?? '').isEmpty)) {
        throw StateError('Unexpected rows');
      }
      await log.writeAsString(
        'Preview, subscribe, refresh and dedup: ${rows.length} rows with bodies',
      );
      repo.dispose();
      await checkSessions(PluginScheduler(db), log);
      if (firstError != null) throw firstError!.exception;
      await log.writeAsString('\nDone', mode: FileMode.append);
      code = 0;
    } catch (e, st) {
      await log.writeAsString('\n$e\n$st', mode: FileMode.append);
    }
    await db.close();
    exit(code);
  });
}

// Drive the actual handoff controls in debug builds. No account, form
// submission, or scripting hook in the plugin protocol is needed.
Future<void> checkSessions(PluginScheduler scheduler, File log) async {
  const a = 'org.example.session-a', b = 'org.example.session-b';
  Future<void> note(String s) =>
      log.writeAsString('\n$s', mode: FileMode.append);
  Future<void> visit(String id, String expected) async {
    final cancel = expected == 'cancel';
    final incomplete = expected == 'incomplete';
    // Hidden Windows test runners do not get foreground events.
    if (Platform.isWindows) {
      WidgetsBinding.instance.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );
    }
    final m = PluginManifest.parse('''{
      "schemaVersion":1,"id":"$id","name":"Session","version":"1.0.0",
      "origins":["https://quotes.toscrape.com"],
      "list":{"request":{"engine":"webview","url":"https://quotes.toscrape.com/login","requiresLogin":true,
      "actions":[{"type":"expand","selector":"details"}],"waitFor":{"selector":"details[open]","timeoutMs":10000}},
      "format":"html","items":"details","fields":{"title":{"selector":"summary"},"guid":{"selector":"summary"}}}
    }''');
    final result = pluginBrowser.load(
      m,
      m.list.request,
      Uri.parse('https://quotes.toscrape.com/login'),
      interactive: true,
      authorize: () async => true,
      scheduler: scheduler,
      mode: RssRefreshMode.foreground,
    );
    Future<void> drive() async {
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        final page = pluginBrowser.value;
        if (page == null) continue;
        dynamic session;
        VoidCallback? press;
        void find(Element el) {
          final w = el.widget;
          if (w.key == ObjectKey(page) && el is StatefulElement) {
            session = el.state;
          }
          if (cancel &&
              w is IconButton &&
              w.icon is Icon &&
              (w.icon as Icon).icon == Icons.close) {
            press = w.onPressed;
          }
          if (!cancel &&
              w is TextButton &&
              w.child is Text &&
              (w.child as Text).data == '继续') {
            press = w.onPressed;
          }
          el.visitChildren(find);
        }

        WidgetsBinding.instance.rootElement!.visitChildren(find);
        if (session?.manual != true || press == null) continue;
        if (!cancel && !incomplete) {
          await session.evaluate(r'''(()=>{
            if(location.origin!=="https://quotes.toscrape.com")return;
            const seen=localStorage.getItem("wepseed-smoke")||"empty";
            localStorage.setItem("wepseed-smoke","stored");
            document.body.innerHTML="<details><summary></summary></details>";
            document.querySelector("summary").textContent=seen;
          })()''');
        }
        press!();
        return;
      }
    }

    try {
      await Future.wait<void>([
        drive(),
        result.then((r) {
          if (cancel ||
              incomplete ||
              !r.body!.contains('<summary>$expected</summary>')) {
            throw StateError('Unexpected session for $id, expected $expected');
          }
        }),
      ], eagerError: true);
    } on PluginFailure catch (e) {
      if (!(cancel && e.kind == PluginFailureKind.waiting ||
          incomplete && e.kind == PluginFailureKind.needsAction)) {
        rethrow;
      }
    }
    await note('$id $expected OK');
  }

  await pluginBrowser.clear(a);
  await pluginBrowser.clear(b);
  await visit(a, 'cancel');
  await visit(a, 'incomplete');
  await visit(a, 'empty');
  await visit(a, 'stored');
  await visit(b, 'empty');
  await pluginBrowser.clear(a);
  await visit(a, 'empty');
  await pluginBrowser.clear(a);
  await pluginBrowser.clear(b);
}
