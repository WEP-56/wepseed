import 'package:drift/native.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/providers/core_providers.dart';
import 'package:wepseed/providers/article_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/data/models/models.dart';
import 'package:wepseed/desktop/desk_chrome.dart';
import 'package:wepseed/desktop/desk_shell.dart';
import 'package:wepseed/desktop/desk_state.dart';
import 'package:wepseed/features/media/media_llm_chat.dart';
import 'package:wepseed/providers/media_chat_providers.dart';
import 'package:wepseed/providers/media_session_provider.dart';

class _Idle extends Notifier<MediaSessionState>
    implements MediaSessionController {
  @override
  MediaSessionState build() => const MediaSessionState();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Chat extends Fake implements MediaChatController {
  @override
  Future<void> resume(Article article) async {}
}

void main() {
  for (final type in [ArticleMediaType.audio, ArticleMediaType.video]) {
    testWidgets('desk opens $type chat as a responsive paper sheet', (
      tester,
    ) async {
      final a = Article(
        id: type.name,
        source: const FeedSource(
          id: 'f',
          name: 'Podcast',
          domain: 'example.org',
        ),
        title: 'Episode',
        summary: 'Notes',
        body: 'Notes',
        publishedAt: DateTime(2026),
        mediaType: type,
        enclosureUrl: 'https://example.org/episode',
      );
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          articleByIdProvider(a.id).overrideWith((ref) => Stream.value(a)),
          mediaSessionProvider.overrideWith(_Idle.new),
          mediaChatControllerProvider.overrideWithValue(_Chat()),
          mediaChatMessagesProvider(
            a.id,
          ).overrideWith((ref) => Stream.value([])),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(1440, 840));
      final desk = container.read(deskProvider.notifier);
      desk.openSheet(0, ArticleSheetSpec(a.id));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: DeskShell()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('一起聊').hitTestable().first);
      await tester.pumpAndSettle();
      expect(
        container.read(deskProvider).panes.last.spec,
        isA<MediaChatSheetSpec>(),
      );
      final chat = find.byType(MediaLlmChat);
      expect(tester.getRect(chat).left, greaterThan(720));
      expect(tester.getSize(chat).height, greaterThan(700));
      for (final width in [980.0, 600.0]) {
        await tester.binding.setSurfaceSize(Size(width, 780));
        await tester.pumpAndSettle();
        expect(tester.widget<DeskDock>(find.byType(DeskDock)).hidden, true);
        expect(
          find
              .descendant(of: chat, matching: find.byType(TextField))
              .hitTestable(),
          findsOneWidget,
        );
      }
      await tester.tap(
        find.descendant(of: chat, matching: find.byTooltip('关闭')),
      );
      await tester.pumpAndSettle();
      expect(container.read(deskProvider).focus, 1);
      expect(chat, findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
