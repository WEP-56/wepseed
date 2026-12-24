import 'package:drift/drift.dart';

@DataClassName('FeedRow')
class Feeds extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get url => text()();
  TextColumn get kind => text().withDefault(const Constant('standard'))();

  /// Standard callers without an explicit key are normalized by the
  /// database insert trigger, including fixtures and legacy callers.
  TextColumn get identityKey => text().withDefault(const Constant(''))();
  TextColumn get pluginId => text().nullable()();
  TextColumn get paramsJson => text().withDefault(const Constant('{}'))();
  TextColumn get runStatus => text().withDefault(const Constant('ready'))();
  IntColumn get historyPage => integer().withDefault(const Constant(1))();
  BoolColumn get historyExhausted =>
      boolean().withDefault(const Constant(false))();
  TextColumn get siteUrl => text().nullable()();
  TextColumn get iconUrl => text().nullable()();
  DateTimeColumn get lastFetchedAt => dateTime().nullable()();
  TextColumn get etag => text().nullable()();
  TextColumn get lastModified => text().nullable()();
  BoolColumn get isPaused => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();

  /// Scheduler-only health (§15.10.6). Not shown in product UI.
  DateTimeColumn get lastSuccessAt => dateTime().nullable()();
  DateTimeColumn get lastErrorAt => dateTime().nullable()();
  TextColumn get lastErrorMessage => text().nullable()();
  IntColumn get consecutiveFailures =>
      integer().withDefault(const Constant(0))();
  IntColumn get avgLatencyMs => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {identityKey},
  ];
}

@DataClassName('ArticleRow')
class Articles extends Table {
  TextColumn get id => text()();
  TextColumn get feedId => text().references(Feeds, #id)();
  TextColumn get guid => text()();
  TextColumn get link => text().nullable()();
  TextColumn get title => text()();
  TextColumn get author => text().nullable()();
  TextColumn get summary => text().withDefault(const Constant(''))();
  TextColumn get contentHtml => text().nullable()();

  /// unknown: legacy (never reclaimed), list: native list, detail: re-fetchable.
  TextColumn get bodyOrigin => text().withDefault(const Constant('unknown'))();
  TextColumn get contentText => text().withDefault(const Constant(''))();
  TextColumn get imageUrl => text().nullable()();
  TextColumn get mediaType => text().withDefault(const Constant('blog'))();
  TextColumn get enclosureUrl => text().nullable()();
  TextColumn get enclosureMime => text().nullable()();
  IntColumn get enclosureLength => integer().nullable()();
  IntColumn get durationSeconds => integer().nullable()();
  RealColumn get imageAspect => real().withDefault(const Constant(1.0))();
  BoolColumn get featured => boolean().withDefault(const Constant(false))();
  TextColumn get tagsJson => text().withDefault(const Constant('[]'))();
  DateTimeColumn get publishedAt => dateTime()();
  DateTimeColumn get fetchedAt => dateTime()();
  BoolColumn get isRead => boolean().withDefault(const Constant(false))();
  BoolColumn get isBookmarked => boolean().withDefault(const Constant(false))();
  DateTimeColumn get readAt => dateTime().nullable()();
  DateTimeColumn get bookmarkedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {feedId, guid},
  ];
}

// Legacy tables kept for schema continuity (no longer primary product path).
class ChatSessions extends Table {
  TextColumn get id => text()();
  TextColumn get articleId => text()();
  TextColumn get companionSnapshotJson => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {articleId},
  ];
}

class ChatMessages extends Table {
  TextColumn get id => text()();
  TextColumn get sessionId => text().references(ChatSessions, #id)();
  TextColumn get role => text()();
  TextColumn get content => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Durable, article-scoped LLM conversation for audio/video detail pages.
@DataClassName('MediaChatMessageRow')
class MediaChatMessages extends Table {
  TextColumn get id => text()();
  TextColumn get articleId => text()();

  /// user | assistant
  TextColumn get role => text()();
  TextColumn get content => text().withDefault(const Constant(''))();

  /// pending | completed | failed
  TextColumn get status => text().withDefault(const Constant('completed'))();
  TextColumn get error => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('CompanionRow')
class Companions extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get styleLabel => text()();
  TextColumn get systemHint => text()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('UserProfileRow')
class UserProfiles extends Table {
  TextColumn get id => text()();
  TextColumn get displayName => text()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class WarmEvents extends Table {
  TextColumn get id => text()();
  TextColumn get type => text()();
  TextColumn get title => text()();
  TextColumn get subtitle => text()();
  TextColumn get articleId => text().nullable()();
  TextColumn get payloadJson => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class AppSettingsRows extends Table {
  @override
  String get tableName => 'app_settings';

  TextColumn get id => text()();
  TextColumn get themeMode => text().withDefault(const Constant('system'))();
  RealColumn get fontScale => real().withDefault(const Constant(1.0))();
  IntColumn get refreshMinutes => integer().withDefault(const Constant(30))();
  BoolColumn get autoRefresh => boolean().withDefault(const Constant(true))();
  BoolColumn get wifiOnly => boolean().withDefault(const Constant(false))();
  BoolColumn get notificationsEnabled =>
      boolean().withDefault(const Constant(true))();
  // Legacy unused columns (kept for migration safety).
  TextColumn get llmBaseUrl =>
      text().withDefault(const Constant('https://api.openai.com/v1'))();
  TextColumn get llmModel =>
      text().withDefault(const Constant('gpt-4o-mini'))();
  BoolColumn get useMockFeed => boolean().withDefault(const Constant(true))();
  TextColumn get commentTrigger =>
      text().withDefault(const Constant('onOpenComments'))();

  /// New-page stream filter JSON: {onlyToday, onlyUnread, feedIds}.
  TextColumn get feedFilterJson => text().withDefault(const Constant('{}'))();

  /// In-app browser: clear cookies when leaving the page (no login persist).
  BoolColumn get browserIncognito =>
      boolean().withDefault(const Constant(false))();

  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('LlmProviderRow')
class LlmProviders extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get protocol => text()();
  TextColumn get baseUrl => text()();
  BoolColumn get isEnabled => boolean().withDefault(const Constant(true))();
  IntColumn get maxConcurrent => integer().withDefault(const Constant(1))();
  IntColumn get requestsPerMinute =>
      integer().withDefault(const Constant(10))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('TranslationPreference')
class TranslationPreferences extends Table {
  TextColumn get requestFormat => text().withDefault(const Constant('auto'))();
  IntColumn get id => integer()();
  BoolColumn get enabled => boolean()();
  TextColumn get model => text().nullable()();
  TextColumn get source => text()();
  TextColumn get target => text()();
  TextColumn get tone => text()();
  BoolColumn get automatic => boolean()();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

class TranslationCache extends Table {
  TextColumn get fingerprint => text()();
  TextColumn get translation => text()();
  @override
  Set<Column<Object>> get primaryKey => {fingerprint};
}

@DataClassName('LlmModelRow')
class LlmModels extends Table {
  IntColumn get contextTokens => integer().nullable()();
  IntColumn get outputTokens => integer().nullable()();
  BoolColumn get vision => boolean().withDefault(const Constant(false))();
  TextColumn get id => text()();
  TextColumn get providerId => text().references(LlmProviders, #id)();
  TextColumn get modelId => text()();
  TextColumn get displayName => text()();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('NetizenRow')
class Netizens extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get styleLabel => text().nullable()();
  TextColumn get systemHint => text()();
  TextColumn get avatarPath => text().nullable()();
  RealColumn get weight => real().withDefault(const Constant(0.6))();
  TextColumn get providerId => text().nullable()();
  TextColumn get modelId => text().nullable()();
  BoolColumn get isEnabled => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('CommentRow')
class Comments extends Table {
  TextColumn get id => text()();
  TextColumn get articleId => text()();
  TextColumn get authorType => text()(); // user | netizen
  TextColumn get netizenId => text().nullable()();
  TextColumn get parentId => text().nullable()();
  TextColumn get content => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Durable top-level comment generation (D-task). Survives process death.
@DataClassName('CommentJobRow')
class CommentJobs extends Table {
  TextColumn get id => text()();
  TextColumn get articleId => text()();

  /// pending | running | completed | failed | cancelled
  TextColumn get status => text()();

  /// off | onBrowse | onOpenComments
  TextColumn get trigger => text()();

  /// JSON array of netizen ids sampled once for this job.
  TextColumn get pickedNetizenIdsJson =>
      text().withDefault(const Constant('[]'))();
  IntColumn get attempt => integer().withDefault(const Constant(0))();
  IntColumn get maxAttempts => integer().withDefault(const Constant(3))();
  TextColumn get lastError => text().nullable()();
  TextColumn get leaseOwner => text().nullable()();
  DateTimeColumn get leaseUntil => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('CommentJobItemRow')
class CommentJobItems extends Table {
  TextColumn get id => text()();
  TextColumn get jobId => text().references(CommentJobs, #id)();
  TextColumn get netizenId => text()();

  /// pending | running | succeeded | skipped | failed
  TextColumn get status => text()();
  IntColumn get attempt => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  TextColumn get commentId => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('PluginRow')
class Plugins extends Table {
  TextColumn get id => text()();
  TextColumn get manifestJson => text()();
  TextColumn get version => text()();
  TextColumn get sourceType => text()();
  TextColumn get updateUrl => text().nullable()();

  /// Device-level opt-in: only explicitly declared public links may sync.
  BoolColumn get shareUpdateUrl =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get autoUpdate => boolean().withDefault(const Constant(false))();

  /// Device-local trust, not synchronized as permission.
  BoolColumn get enabled => boolean().withDefault(const Constant(false))();
  TextColumn get previousManifestJson => text().nullable()();
  TextColumn get previousVersion => text().nullable()();
  TextColumn get etag => text().nullable()();
  TextColumn get lastModified => text().nullable()();
  DateTimeColumn get lastCheckedAt => dateTime().nullable()();
  TextColumn get lastError => text().nullable()();
  TextColumn get candidateManifestJson => text().nullable()();
  TextColumn get candidateUpdateUrl => text().nullable()();
  TextColumn get candidateEtag => text().nullable()();
  TextColumn get candidateLastModified => text().nullable()();
  TextColumn get blockedVersion => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('PluginIndexRow')
class PluginIndexes extends Table {
  TextColumn get url => text()();
  TextColumn get manifestJson => text()();
  TextColumn get etag => text().nullable()();
  TextColumn get lastModified => text().nullable()();
  DateTimeColumn get lastCheckedAt => dateTime().nullable()();
  TextColumn get lastError => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {url};
}

@DataClassName('SceneRow')
class Scenes extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('SceneFeed')
class SceneFeeds extends Table {
  TextColumn get sceneId =>
      text().references(Scenes, #id, onDelete: KeyAction.cascade)();
  TextColumn get feedId =>
      text().references(Feeds, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column<Object>> get primaryKey => {sceneId, feedId};
}

@DataClassName('SceneSetting')
class SceneSettings extends Table {
  TextColumn get id => text()();
  TextColumn get activeSceneId => text().nullable()();
  TextColumn get preferencesJson => text().withDefault(const Constant('{}'))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// A remote read may arrive before its article, especially for inactive scenes.
@DataClassName('SyncedArticleRead')
class SyncedArticleReads extends Table {
  TextColumn get id => text()();
  DateTimeColumn get readAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
