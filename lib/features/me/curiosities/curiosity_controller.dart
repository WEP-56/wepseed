import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/models.dart';
import '../../../providers/core_providers.dart';
import '../../../providers/me_providers.dart';
import 'solar_almanac.dart';
import 'specimen_catalog.dart';

const String kSpecimenEventPrefix = 'spec:';
const String kCapsuleEventPrefix = 'capsule:';

/// Map of unlocked specimen id -> first unlocked timestamp.
final unlockedSpecimensProvider = Provider<Map<String, DateTime>>((ref) {
  final events = ref.watch(meTimelineProvider).value ?? const <MeEvent>[];
  final map = <String, DateTime>{};
  for (final e in events) {
    if (e.type != MeEventType.specimen) continue;
    if (!e.id.startsWith(kSpecimenEventPrefix)) continue;
    final id = e.id.substring(kSpecimenEventPrefix.length);
    if (!kSpecimensById.containsKey(id)) continue;
    map.putIfAbsent(id, () => e.createdAt);
  }
  return map;
});

/// User's folded seasonal time-capsule notes (most recent first).
final seasonalCapsulesProvider = Provider<List<MeEvent>>((ref) {
  final events = ref.watch(meTimelineProvider).value ?? const <MeEvent>[];
  return events
      .where(
        (e) =>
            e.type == MeEventType.specimen &&
            e.id.startsWith(kCapsuleEventPrefix),
      )
      .toList();
});

final curiosityControllerProvider = Provider<CuriosityController>((ref) {
  return CuriosityController(ref);
});

class CuriosityController {
  CuriosityController(this._ref);

  final Ref _ref;
  final Set<String> _inFlight = <String>{};

  Future<SpecimenDef?> unlock(String specimenId, {DateTime? now}) async {
    final def = kSpecimensById[specimenId];
    if (def == null) return null;

    final unlocked = _ref.read(unlockedSpecimensProvider);
    if (unlocked.containsKey(specimenId) || _inFlight.contains(specimenId)) {
      return null;
    }

    _inFlight.add(specimenId);
    final at = now ?? DateTime.now();
    try {
      await _ref
          .read(warmEventRepositoryProvider)
          .add(
            MeEvent(
              id: '$kSpecimenEventPrefix$specimenId',
              type: MeEventType.specimen,
              createdAt: at,
              title: def.name,
              subtitle: def.inscription,
            ),
          );
      final combined = <String>{...unlocked.keys, specimenId};
      await _unlockCascades(combined, at);
      return def;
    } finally {
      _inFlight.remove(specimenId);
    }
  }

  /// Evaluates passive almanac, seasonal, and reading-trail collectibles.
  Future<List<SpecimenDef>> evaluatePassive({
    required AlmanacSnapshot almanac,
    required bool isDark,
    required int readCount,
    required int bookmarkCount,
    required int totalArticleCount,
    required int feedCount,
    required bool hasMedia,
    required List<MeEvent> trailEvents,
  }) async {
    final now = almanac.now;
    final currentUnlocked = <String>{
      ..._ref.read(unlockedSpecimensProvider).keys,
    };
    final candidates = <String>[
      // Seasonal & astronomical
      almanac.solarTerm.id,
      shichenSpecimenId(((now.hour + 1) ~/ 2) % 12),
      almanac.moon.phase.id,
      if (almanac.specialDay != null) almanac.specialDay!.id,

      // Theme & time secrets
      if (isDark) 'secret_dark_paper' else 'secret_light_paper',
      if (almanac.isSymmetricTime) 'secret_clock',
      if (almanac.isWeekend) 'weekend_slow',

      // Time-of-day reading moods
      if (now.hour >= 5 && now.hour < 8) 'time_dawn',
      if (now.hour >= 13 && now.hour < 17) 'time_afternoon',
      if (now.hour >= 17 && now.hour < 20) 'time_dusk',
      if (now.hour < 5) 'time_night_owl',

      // Reading counts
      if (readCount >= 1) 'read_first',
      if (readCount >= 10) 'read_ten',
      if (readCount >= 25) 'keep_inkstick',
      if (readCount >= 50) 'read_fifty',
      if (readCount >= 100) 'read_hundred',

      // Bookmark counts
      if (bookmarkCount >= 1) 'bookmark_first',
      if (bookmarkCount >= 3) 'keep_ginkgo',
      if (bookmarkCount >= 10) 'bookmark_ten',
      if (bookmarkCount >= 30) 'bookmark_thirty',

      // Shelf & feeds & media
      if (totalArticleCount >= 20) 'keep_paperweight',
      if (feedCount >= 5) 'feeds_five',
      if (feedCount >= 10) 'keep_scissors',
      if (hasMedia) 'media_traveler',
    ];

    var chatCount = 0;
    for (final e in trailEvents) {
      switch (e.type) {
        case MeEventType.dwell:
          candidates.add('trace_dwell');
        case MeEventType.binge:
          candidates.add('trace_binge');
        case MeEventType.streak:
          candidates.add('trace_streak');
        case MeEventType.nightOwl:
          candidates.add('time_night_owl');
        case MeEventType.chat:
          chatCount++;
          candidates.add('social_chat');
        case MeEventType.bookmark:
        case MeEventType.specimen:
          break;
      }
    }
    if (chatCount >= 3) candidates.add('keep_hourglass');
    if (trailEvents.length >= 10) candidates.add('keep_stitch');

    final newlyUnlocked = <SpecimenDef>[];
    final repo = _ref.read(warmEventRepositoryProvider);
    for (final id in candidates.toSet()) {
      if (currentUnlocked.contains(id) || _inFlight.contains(id)) continue;
      final def = kSpecimensById[id];
      if (def == null) continue;
      _inFlight.add(id);
      try {
        await repo.add(
          MeEvent(
            id: '$kSpecimenEventPrefix$id',
            type: MeEventType.specimen,
            createdAt: now,
            title: def.name,
            subtitle: def.inscription,
          ),
        );
        currentUnlocked.add(id);
        newlyUnlocked.add(def);
      } finally {
        _inFlight.remove(id);
      }
    }

    final cascaded = await _unlockCascades(currentUnlocked, now);
    newlyUnlocked.addAll(cascaded);
    return newlyUnlocked;
  }

  Future<List<SpecimenDef>> _unlockCascades(
    Set<String> unlockedIds,
    DateTime at,
  ) async {
    final extras = <String>[];
    if (unlockedIds.contains('secret_dark_paper') &&
        unlockedIds.contains('secret_light_paper')) {
      extras.add('secret_dual_ink');
    }

    final shichenCount = unlockedIds
        .where((id) => id.startsWith('shichen_'))
        .length;
    if (shichenCount >= 3) {
      extras.add('keep_teacup');
    }

    const dayShichen = {
      'shichen_3',
      'shichen_4',
      'shichen_5',
      'shichen_6',
      'shichen_7',
      'shichen_8',
    };
    const nightShichen = {
      'shichen_0',
      'shichen_1',
      'shichen_2',
      'shichen_9',
      'shichen_10',
      'shichen_11',
    };
    if (unlockedIds.any(dayShichen.contains) &&
        unlockedIds.any(nightShichen.contains)) {
      extras.add('secret_day_night');
    }

    final termCount = unlockedIds
        .where((id) => id.startsWith('term_'))
        .length;
    if (termCount >= 2) {
      extras.add('keep_scroll');
    }

    if (unlockedIds.length >= 5) extras.add('keep_tweezers');
    if (unlockedIds.length >= 10) extras.add('secret_collector');
    if (unlockedIds.length >= 20) extras.add('keep_quill');

    final added = <SpecimenDef>[];
    final repo = _ref.read(warmEventRepositoryProvider);
    for (final id in extras) {
      if (unlockedIds.contains(id) || _inFlight.contains(id)) continue;
      final def = kSpecimensById[id];
      if (def == null) continue;
      _inFlight.add(id);
      try {
        await repo.add(
          MeEvent(
            id: '$kSpecimenEventPrefix$id',
            type: MeEventType.specimen,
            createdAt: at,
            title: def.name,
            subtitle: def.inscription,
          ),
        );
        unlockedIds.add(id);
        added.add(def);
      } finally {
        _inFlight.remove(id);
      }
    }
    return added;
  }

  Future<void> saveSeasonalNote({
    required SeasonKind season,
    required String note,
  }) async {
    final trimmed = note.trim();
    if (trimmed.isEmpty) return;
    final now = DateTime.now();
    await _ref
        .read(warmEventRepositoryProvider)
        .add(
          MeEvent(
            id: '$kCapsuleEventPrefix${season.name}',
            type: MeEventType.specimen,
            createdAt: now,
            title: '${season.label}笺 · 折角寄语',
            subtitle: trimmed,
          ),
        );
    await unlock('secret_capsule', now: now);
    await unlock('keep_waxseal', now: now);
  }
}
