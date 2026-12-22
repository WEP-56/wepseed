import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/models/models.dart';
import 'package:wepseed/data/repositories/drift_warm_event_repository.dart';
import 'package:wepseed/features/me/curiosities/solar_almanac.dart';
import 'package:wepseed/features/me/curiosities/specimen_catalog.dart';

void main() {
  group('Solar almanac', () {
    test('resolves all 4 seasons and solar terms across the year', () {
      final spring = AlmanacSnapshot.forDate(DateTime(2026, 3, 25, 9, 0));
      final summer = AlmanacSnapshot.forDate(DateTime(2026, 6, 22, 14, 0));
      final autumn = AlmanacSnapshot.forDate(DateTime(2026, 9, 25, 18, 0));
      final winter = AlmanacSnapshot.forDate(DateTime(2026, 12, 22, 23, 30));

      expect(spring.season, SeasonKind.spring);
      expect(summer.season, SeasonKind.summer);
      expect(autumn.season, SeasonKind.autumn);
      expect(winter.season, SeasonKind.winter);
      expect(winter.solarTerm.id, 'term_dongzhi');
      expect(winter.specialDay?.id, 'day_solstice_night');
      expect(winter.daysToNextTerm, inInclusiveRange(1, 16));
    });

    test('computes moon phase, shichen, gan-zhi and daily slip cleanly', () {
      final snap = AlmanacSnapshot.forDate(DateTime(2026, 10, 24, 12, 21));
      expect(snap.ganZhiYear, '丙午年');
      expect(snap.shichen.branch, '午');
      expect(snap.specialDay?.id, 'day_programmer');
      expect(snap.isSymmetricTime, isTrue);
      expect(snap.moon.illumination, inInclusiveRange(0.0, 1.0));
      expect(snap.dailySlip.suit, isNotEmpty);
      expect(kDailySlips.length, 36);
    });
  });

  group('Specimen catalog', () {
    test('has 112 unique specimens across all 7 categories', () {
      expect(kAllSpecimens.length, 112);
      expect(kSpecimensById.length, kAllSpecimens.length);
      for (final cat in SpecimenCategory.values) {
        expect(specimensInCategory(cat), isNotEmpty);
      }
    });
  });

  group('Specimen & capsule persistence', () {
    late AppDatabase db;
    late DriftWarmEventRepository repo;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      repo = DriftWarmEventRepository(db);
    });

    tearDown(() => db.close());

    test('deduplicates specimens by id and upserts seasonal capsules', () async {
      final t1 = DateTime(2026, 12, 22, 10, 0);
      final t2 = DateTime(2026, 12, 22, 11, 0);

      await repo.add(
        MeEvent(
          id: 'spec:term_dongzhi',
          type: MeEventType.specimen,
          createdAt: t1,
          title: '冬至',
          subtitle: '初印',
        ),
      );
      await repo.add(
        MeEvent(
          id: 'spec:term_dongzhi',
          type: MeEventType.specimen,
          createdAt: t2,
          title: '冬至',
          subtitle: '重复写入应忽略',
        ),
      );

      await repo.add(
        MeEvent(
          id: 'capsule:winter',
          type: MeEventType.specimen,
          createdAt: t1,
          title: '冬笺 · 折角寄语',
          subtitle: '第一版',
        ),
      );
      await repo.add(
        MeEvent(
          id: 'capsule:winter',
          type: MeEventType.specimen,
          createdAt: t2,
          title: '冬笺 · 折角寄语',
          subtitle: '第二版更新',
        ),
      );

      final all = await repo.watch().first;
      final spec = all.where((e) => e.id == 'spec:term_dongzhi').single;
      final cap = all.where((e) => e.id == 'capsule:winter').single;
      expect(spec.subtitle, '初印');
      expect(cap.subtitle, '第二版更新');
    });
  });
}
