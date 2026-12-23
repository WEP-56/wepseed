import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/models/models.dart';
import 'package:wepseed/data/plugins/manifest.dart';
import 'package:wepseed/data/plugins/parser.dart';
import 'package:wepseed/data/plugins/template.dart';
import 'package:wepseed/data/plugins/transport.dart';

const _manifestPath = 'docs/plugins/examples/lofi-radio.json';
const _fixture = {
  'tracks': {
    '3 A.M. Radio.mp3': {
      'title': '3 A.M. Radio',
      'artist': 'Purrple Cat',
      'album': 'City Nights 3',
      'download': 'https://example.org/official.mp3',
    },
    '猫 & 雨.mp3': {'download': 'https://example.org/artist-track'},
    'First Snow.mp3': {'title': 'Metadata only', 'download': null},
    'Winter Morning.mp3': {'title': 'Metadata only'},
    'blank.mp3': {'download': '   '},
  },
};
PluginManifest _read() =>
    PluginManifest.parse(File(_manifestPath).readAsStringSync());
PluginManifest _change(void Function(Map<String, dynamic>) update) {
  final map =
      jsonDecode(File(_manifestPath).readAsStringSync())
          as Map<String, dynamic>;
  update(map);
  return PluginManifest.parse(jsonEncode(map));
}

void main() {
  test(
    'Lofi Radio metadata entries -> stable and scoped playable tracks',
    () async {
      final manifest = _read();
      final uri = expandPluginUrl(manifest, manifest.list, {});
      expect(uri.toString(), 'https://lofi.radio/track-info.json');
      expect(manifest.origins, ['https://lofi.radio']);
      expect(manifest.icon, 'https://lofi.radio/Livestream.jpg');
      final rows = await parsePluginList(manifest, jsonEncode(_fixture), uri);
      expect(rows.skipped, 3);
      expect(rows.feed.items.length, 2);
      final first = rows.feed.items[0];
      expect(first.guid, '3 A.M. Radio.mp3');
      expect(first.title, '3 A.M. Radio');
      expect(first.author, 'Purrple Cat');
      expect(first.summary, 'City Nights 3');
      expect(first.link, 'https://lofi.radio/');
      expect(first.mediaType, ArticleMediaType.audio);
      expect(first.enclosureMime, 'audio/mpeg');
      expect(
        first.enclosureUrl,
        'https://lofi.radio/songs/3%20A.M.%20Radio.mp3',
      );
      final second = rows.feed.items[1];
      expect(second.guid, '猫 & 雨.mp3');
      expect(second.title, '猫 & 雨');
      expect(second.author, 'Purrple Cat');
      expect(
        second.enclosureUrl,
        'https://lofi.radio/songs/%E7%8C%AB%20%26%20%E9%9B%A8.mp3',
      );
      // Missing publication time uses first-discovery fallback in the store.
      expect(rows.missingPublishedAt, {'3 A.M. Radio.mp3', '猫 & 雨.mp3'});
    },
  );

  test(
    'entries/presence guard deliberately exclude metadata-only rows',
    () async {
      final m = _read(), uri = Uri.parse('https://lofi.radio/track-info.json');
      final excluded = await parsePluginList(
        m,
        '{"tracks":{"x.mp3":{"download":null},"y.mp3":{}}}',
        uri,
      );
      expect(excluded.feed.items, isEmpty);
      expect(excluded.skipped, 2);
      await expectLater(
        parsePluginList(m, '{"tracks":[]}', uri),
        throwsFormatException,
      );
      await expectLater(
        parsePluginList(m, '{"tracks":{"x.mp3":{"download":[]}}}', uri),
        throwsFormatException,
      );
      final presence = await parsePluginList(
        m,
        '{"tracks":{"x.mp3":{"download":false},"y.mp3":{"download":0}}}',
        uri,
      );
      expect(presence.feed.items.length, 2);
      // An eligible row without valid title/identity is still a rule mismatch.
      await expectLater(
        parsePluginList(
          m,
          '{"tracks":{"../evil.mp3":{"download":"yes"}}}',
          uri,
        ),
        throwsFormatException,
      );
      final fallback = await parsePluginList(
        m,
        '{"tracks":{"../evil.mp3":{"download":"yes","title":"Metadata title"}}}',
        uri,
      );
      expect(fallback.feed.items.single.guid, 'https://lofi.radio/');
      expect(fallback.feed.items.single.enclosureUrl, isNull);
    },
  );

  test(
    'new fields preserve strict scope and reject dynamic origin/authority',
    () {
      for (final bad in [
        'https://{{value}}/x',
        'https://lofi.radio:{{value}}/songs/x',
        'https://other.example/songs/{{value}}',
        'https://lofi.radio/?{{value}}=x',
        'https://lofi.radio/{{value}}/{{value}}',
        'https://lofi.radio/{{params.uid}}',
        'https://lofi.radio/{{value}}#fragment',
        'https://lofi.radio/{{value}}/{{unexpected}}',
        'https://lofi.radio/songs',
        'https://lofi.radio/songs/%{{value}}',
        'https://lofi.radio/songs/%2{{value}}',
        'https://lofi.radio/songs/{{value}}%g0',
        'https://lofi.radio/{{value',
      ]) {
        expect(
          () => _change(
            (m) => m['list']['fields']['enclosureUrl']['urlTemplate'] = bad,
          ),
          throwsFormatException,
          reason: bad,
        );
      }
      expect(
        () => _change(
          (m) => m['list']['fields']['title'] = {
            'path': r'$.value.title',
            'value': 'title',
          },
        ),
        throwsFormatException,
      );
      expect(
        () => _change((m) => m['list']['fields']['title'] = {'value': ''}),
        throwsFormatException,
      );
      expect(
        () => _change(
          (m) => m['list']['fields']['title'] = {
            'value': 'abc',
            'urlTemplate': 'https://lofi.radio/{{value}}',
          },
        ),
        throwsFormatException,
      );
      expect(
        () => _change(
          (m) => m['list']['request']['url'] = 'https://lofi.radio/%2X',
        ),
        throwsFormatException,
      );
      expect(
        () => _change((m) => m['list']['itemsMode'] = 'wildcard'),
        throwsFormatException,
      );
      expect(
        () => _change((m) => m['list']['format'] = 'html'),
        throwsFormatException,
      );
      expect(
        () => _change(
          (m) => m['list']['itemsRequire'] = r'$.value[?(@.download)]',
        ),
        throwsFormatException,
      );
      expect(
        () => _change((m) {
          m['detail'] = {
            'request': {'url': 'https://lofi.radio/'},
            'format': 'json',
            'itemsMode': 'entries',
            'fields': {
              'contentText': {'value': 'text'},
            },
          };
        }),
        throwsFormatException,
      );
    },
  );

  test(
    'field URL templates use one RFC3986 encoding and reject path escapes',
    () async {
      final m = _change((map) {
        map['list']['fields']['guid'] = {'path': r'$.key'};
        map['list']['fields']['title'] = {'path': r'$.key'};
        map['list']['fields']['enclosureUrl'] = {
          'path': r'$.key',
          'urlTemplate': 'https://lofi.radio/songs/{{value}}',
        };
      });
      final uri = Uri.parse('https://lofi.radio/track-info.json');
      final data = jsonEncode({
        'tracks': {
          '../escape': {'download': 'present'},
          '..': {'download': 'present'},
          'https://evil.test/song.mp3': {'download': 'present'},
          '50% !.mp3': {'download': 'present'},
        },
      });
      final items = (await parsePluginList(m, data, uri)).feed.items;
      expect(items[0].enclosureUrl, isNull);
      expect(items[1].enclosureUrl, isNull);
      // Absolute-looking input is an encoded path segment, never a new host.
      expect(
        items[2].enclosureUrl,
        'https://lofi.radio/songs/https%3A%2F%2Fevil.test%2Fsong.mp3',
      );
      expect(items[3].enclosureUrl, 'https://lofi.radio/songs/50%25%20%21.mp3');
    },
  );

  test('literal and guard support ordinary array rows and HTML fields', () async {
    final m = _change((map) {
      map['list'].remove('itemsMode');
      map['list']['itemsRequire'] = r'$.active';
      map['list']['fields'] = {
        'title': {'value': 'Audio'},
        'guid': {'path': r'$.id'},
        'mediaType': {'value': 'audio'},
        'enclosureUrl': {
          'path': r'$.file',
          'urlTemplate': 'https://lofi.radio/songs/{{value}}',
        },
      };
    });
    final uri = Uri.parse('https://lofi.radio/track-info.json');
    final result = await parsePluginList(
      m,
      '{"tracks":[{"id":1,"active":true,"file":"a.mp3"},{"id":2,"file":"b.mp3"}]}',
      uri,
    );
    expect(result.feed.items.single.title, 'Audio');
    expect(result.skipped, 1);
    final htmlManifest = _change((map) {
      map['list'] = {
        'request': {'url': 'https://lofi.radio/'},
        'format': 'html',
        'items': 'article',
        'fields': {
          'title': {'selector': 'a'},
          'link': {'selector': 'a', 'attr': 'href'},
          'author': {'value': 'Purrple Cat'},
        },
      };
    });
    final parsed = await parsePluginList(
      htmlManifest,
      '<article><a href="/">Song</a></article>',
      Uri.parse('https://lofi.radio/'),
    );
    expect(parsed.feed.items.single.author, 'Purrple Cat');
  });

  // Deliberately opt-in. Fetch the artist's public metadata once and one
  // ordinary site-player MP3, not the entire rotation. The owned temporary
  // directory is removed after the check.
  test(
    'live Lofi catalog and one public player MP3 via pinned transport',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final transport = PluginTransport(db);
      final m = _read();
      final uri = expandPluginUrl(m, m.list, {});
      final response = await transport.get(
        uri,
        allowedOrigins: m.origins.toSet(),
        format: 'json',
      );
      final parsed = await parsePluginList(
        m,
        response.body!,
        response.finalUrl,
      );
      final metadata = jsonDecode(response.body!) as Map<String, dynamic>;
      final entries = metadata['tracks'] as Map<String, dynamic>;
      final eligible = entries.entries.where((entry) {
        final row = entry.value;
        return row is Map &&
            row['download'] is String &&
            (row['download'] as String).trim().isNotEmpty;
      }).length;
      expect(parsed.feed.items.length, eligible);
      expect(parsed.feed.items, isNotEmpty);
      expect(
        parsed.feed.items.every(
          (i) =>
              i.enclosureUrl != null && m.permits(Uri.parse(i.enclosureUrl!)),
        ),
        isTrue,
      );
      debugPrint(
        'Lofi metadata entries=${entries.length}, public rotation=${parsed.feed.items.length}, skipped=${parsed.skipped}',
      );
    },
    skip: Platform.environment['WEPSEED_LOFI_LIVE'] != '1'
        ? 'Set WEPSEED_LOFI_LIVE=1 for live list verification'
        : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
