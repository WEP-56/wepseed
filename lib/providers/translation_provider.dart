import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/db/app_database.dart';
import '../data/translation/translator.dart';
import 'core_providers.dart';

const defaultTranslation = TranslationPreference(
  id: 1,
  enabled: false,
  source: 'en',
  target: 'zh',
  tone: '自然',
  automatic: false,
  requestFormat: 'auto',
);

final translationPreferencesProvider = StreamProvider<TranslationPreference>((
  ref,
) {
  final db = ref.watch(databaseProvider);
  return db
      .select(db.translationPreferences)
      .watchSingleOrNull()
      .map((p) => p ?? defaultTranslation);
});
final translatorProvider = Provider(
  (ref) => ArticleTranslator(
    ref.watch(databaseProvider),
    ref.watch(llmProviderRepositoryProvider),
    ref.watch(llmClientProvider),
  ),
);
