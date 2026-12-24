import 'package:flutter/material.dart';

enum MeEventType { bookmark, chat, dwell, binge, streak, nightOwl, specimen }

enum CommentTrigger { off, onBrowse, onOpenComments }

enum LlmProtocol { openaiChatCompletions, openaiResponses, anthropicMessages }

enum CommentAuthorType { user, netizen }

enum ArticleMediaType { blog, audio, video }

enum MediaChatMessageStatus { pending, completed, failed }

class FeedSource {
  const FeedSource({
    required this.id,
    required this.name,
    required this.domain,
    this.url,
    this.siteUrl,
    this.isPaused = false,
    this.kind = 'standard',
    this.identityKey,
    this.pluginId,
    this.paramsJson = '{}',
    this.runStatus = 'ready',
    this.historyPage = 1,
    this.historyExhausted = false,
    this.lastErrorMessage,
  });

  final String id;
  final String name;
  final String domain;
  final String? url;
  final String? siteUrl;
  final bool isPaused;
  final String kind;
  final String? identityKey;
  final String? pluginId;
  final String paramsJson;
  final String runStatus;
  final int historyPage;
  final bool historyExhausted;
  final String? lastErrorMessage;
}

class Article {
  const Article({
    required this.id,
    this.guid,
    required this.source,
    required this.title,
    required this.summary,
    required this.body,
    required this.publishedAt,
    this.link,
    this.contentHtml,
    this.imageUrl,
    this.imageAspect = 1.0,
    this.featured = false,
    this.tags = const [],
    this.isRead = false,
    this.isBookmarked = false,
    this.bodyOrigin = 'unknown',
    this.mediaType = ArticleMediaType.blog,
    this.enclosureUrl,
    this.enclosureMime,
    this.enclosureLength,
    this.durationSeconds,
  });

  final String id;
  final String? guid;
  final FeedSource source;
  final String title;
  final String summary;

  /// Plain-text body (stripped HTML) — fallback when [contentHtml] is empty.
  final String body;
  final DateTime publishedAt;
  final String? link;

  /// Raw HTML from RSS content:encoded / Atom content (Phase C render).
  final String? contentHtml;
  final String? imageUrl;
  final double imageAspect;
  final bool featured;
  final List<String> tags;
  final bool isRead;
  final bool isBookmarked;
  final String bodyOrigin;
  final ArticleMediaType mediaType;
  final String? enclosureUrl;
  final String? enclosureMime;
  final int? enclosureLength;
  final int? durationSeconds;

  bool get hasImage => imageUrl != null && imageUrl!.isNotEmpty;

  bool get hasHtmlBody => contentHtml != null && contentHtml!.trim().isNotEmpty;

  bool get isMedia => mediaType != ArticleMediaType.blog;

  bool get hasPlayableMedia =>
      isMedia && enclosureUrl != null && enclosureUrl!.trim().isNotEmpty;

  /// Lead summary under title: hide when it duplicates the body start.
  bool get showSummaryAsLead {
    final s = summary.trim();
    if (s.isEmpty) return false;
    final plain = body.trim();
    if (plain.isEmpty) return true;
    if (plain == s) return false;
    if (plain.startsWith(s)) return false;
    return true;
  }
}

class MediaChatMessage {
  const MediaChatMessage({
    required this.id,
    required this.articleId,
    required this.role,
    required this.content,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.error,
  });

  final String id;
  final String articleId;
  final String role;
  final String content;
  final MediaChatMessageStatus status;
  final String? error;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isUser => role == 'user';
}

String mediaChatMessageStatusToDb(MediaChatMessageStatus value) => value.name;

MediaChatMessageStatus mediaChatMessageStatusFromDb(String value) =>
    switch (value) {
      'pending' => MediaChatMessageStatus.pending,
      'failed' => MediaChatMessageStatus.failed,
      _ => MediaChatMessageStatus.completed,
    };

String articleMediaTypeToDb(ArticleMediaType type) => type.name;

ArticleMediaType articleMediaTypeFromDb(String value) => switch (value) {
  'audio' => ArticleMediaType.audio,
  'video' => ArticleMediaType.video,
  _ => ArticleMediaType.blog,
};

class UserProfile {
  const UserProfile({required this.displayName});

  final String displayName;

  UserProfile copyWith({String? displayName}) {
    return UserProfile(displayName: displayName ?? this.displayName);
  }
}

class MeEvent {
  const MeEvent({
    required this.id,
    required this.type,
    required this.createdAt,
    required this.title,
    required this.subtitle,
    this.articleId,
  });

  final String id;
  final MeEventType type;
  final DateTime createdAt;
  final String title;
  final String subtitle;
  final String? articleId;
}

class LlmProvider {
  const LlmProvider({
    required this.id,
    required this.name,
    required this.protocol,
    required this.baseUrl,
    this.isEnabled = true,
    this.maxConcurrent = 1,
    this.requestsPerMinute = 10,
    this.sortOrder = 0,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final LlmProtocol protocol;
  final String baseUrl;
  final bool isEnabled;

  /// Maximum in-flight requests shared by all netizens using this provider.
  final int maxConcurrent;

  /// Sliding-window request budget shared by this provider.
  final int requestsPerMinute;
  final int sortOrder;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  LlmProvider copyWith({
    String? id,
    String? name,
    LlmProtocol? protocol,
    String? baseUrl,
    bool? isEnabled,
    int? maxConcurrent,
    int? requestsPerMinute,
    int? sortOrder,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return LlmProvider(
      id: id ?? this.id,
      name: name ?? this.name,
      protocol: protocol ?? this.protocol,
      baseUrl: baseUrl ?? this.baseUrl,
      isEnabled: isEnabled ?? this.isEnabled,
      maxConcurrent: maxConcurrent ?? this.maxConcurrent,
      requestsPerMinute: requestsPerMinute ?? this.requestsPerMinute,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class LlmModel {
  final int? contextTokens;
  final int? outputTokens;
  final bool vision;
  const LlmModel({
    this.contextTokens,
    this.outputTokens,
    this.vision = false,
    required this.id,
    required this.providerId,
    required this.modelId,
    required this.displayName,
    this.isDefault = false,
    this.sortOrder = 0,
  });

  final String id;
  final String providerId;
  final String modelId;
  final String displayName;
  final bool isDefault;
  final int sortOrder;

  LlmModel copyWith({
    String? id,
    String? providerId,
    String? modelId,
    String? displayName,
    bool? isDefault,
    int? sortOrder,
  }) {
    return LlmModel(
      contextTokens: contextTokens,
      outputTokens: outputTokens,
      vision: vision,
      id: id ?? this.id,
      providerId: providerId ?? this.providerId,
      modelId: modelId ?? this.modelId,
      displayName: displayName ?? this.displayName,
      isDefault: isDefault ?? this.isDefault,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }
}

class Netizen {
  const Netizen({
    required this.id,
    required this.name,
    required this.systemHint,
    this.styleLabel,
    this.avatarPath,
    this.weight = 0.6,
    this.providerId,
    this.modelId,
    this.isEnabled = true,
    this.sortOrder = 0,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String systemHint;
  final String? styleLabel;
  final String? avatarPath;
  final double weight;
  final String? providerId;
  final String? modelId;
  final bool isEnabled;
  final int sortOrder;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  Netizen copyWith({
    String? id,
    String? name,
    String? systemHint,
    String? styleLabel,
    String? avatarPath,
    bool clearAvatar = false,
    double? weight,
    String? providerId,
    String? modelId,
    bool clearProvider = false,
    bool clearModel = false,
    bool? isEnabled,
    int? sortOrder,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Netizen(
      id: id ?? this.id,
      name: name ?? this.name,
      systemHint: systemHint ?? this.systemHint,
      styleLabel: styleLabel ?? this.styleLabel,
      avatarPath: clearAvatar ? null : (avatarPath ?? this.avatarPath),
      weight: weight ?? this.weight,
      providerId: clearProvider ? null : (providerId ?? this.providerId),
      modelId: clearModel ? null : (modelId ?? this.modelId),
      isEnabled: isEnabled ?? this.isEnabled,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class Comment {
  const Comment({
    required this.id,
    required this.articleId,
    required this.authorType,
    required this.content,
    required this.createdAt,
    this.netizenId,
    this.parentId,
  });

  final String id;
  final String articleId;
  final CommentAuthorType authorType;
  final String? netizenId;
  final String? parentId;
  final String content;
  final DateTime createdAt;

  bool get isTopLevel => parentId == null;
}

/// Local display preferences. A selected but empty source group intentionally
/// matches nothing. These options never participate in refresh scheduling.
enum FeedTimeRange { all, today, last7Days, last30Days }

enum FeedReadRange { all, unread, read }

class FeedFilter {
  const FeedFilter({
    bool onlyToday = false,
    bool onlyUnread = false,
    FeedTimeRange? timeRange,
    FeedReadRange? readRange,
    this.onlyBookmarked = false,
    this.mediaTypes = const {},
    this.sourceKinds = const {},
    this.feedIds = const {},
    bool? restrictFeedIds,
  }) : timeRange =
           timeRange ?? (onlyToday ? FeedTimeRange.today : FeedTimeRange.all),
       readRange =
           readRange ?? (onlyUnread ? FeedReadRange.unread : FeedReadRange.all),
       _restrictFeedIds = restrictFeedIds;

  final FeedTimeRange timeRange;
  final FeedReadRange readRange;
  final bool onlyBookmarked;
  final Set<ArticleMediaType> mediaTypes;
  final Set<String> sourceKinds;
  final Set<String> feedIds;
  final bool? _restrictFeedIds;

  bool get onlyToday => timeRange == FeedTimeRange.today;
  bool get onlyUnread => readRange == FeedReadRange.unread;
  bool get restrictFeedIds => _restrictFeedIds ?? feedIds.isNotEmpty;
  bool get limitsRefresh => false;
  int get activeCount =>
      (timeRange != FeedTimeRange.all ? 1 : 0) +
      (readRange != FeedReadRange.all ? 1 : 0) +
      (onlyBookmarked ? 1 : 0) +
      (mediaTypes.isNotEmpty ? 1 : 0) +
      (sourceKinds.isNotEmpty ? 1 : 0) +
      (restrictFeedIds ? 1 : 0);
  bool get isDefault => activeCount == 0;

  FeedFilter copyWith({
    bool? onlyToday,
    bool? onlyUnread,
    FeedTimeRange? timeRange,
    FeedReadRange? readRange,
    bool? onlyBookmarked,
    Set<ArticleMediaType>? mediaTypes,
    Set<String>? sourceKinds,
    Set<String>? feedIds,
    bool? restrictFeedIds,
  }) => FeedFilter(
    timeRange:
        timeRange ??
        (onlyToday == null
            ? this.timeRange
            : (onlyToday ? FeedTimeRange.today : FeedTimeRange.all)),
    readRange:
        readRange ??
        (onlyUnread == null
            ? this.readRange
            : (onlyUnread ? FeedReadRange.unread : FeedReadRange.all)),
    onlyBookmarked: onlyBookmarked ?? this.onlyBookmarked,
    mediaTypes: mediaTypes ?? this.mediaTypes,
    sourceKinds: sourceKinds ?? this.sourceKinds,
    feedIds: feedIds ?? this.feedIds,
    restrictFeedIds:
        restrictFeedIds ??
        (feedIds == null ? this.restrictFeedIds : feedIds.isNotEmpty),
  );

  factory FeedFilter.fromJson(Map<String, dynamic> json) {
    Set<String> strings(Object? value) => value is List
        ? value.whereType<String>().where((s) => s.isNotEmpty).toSet()
        : {};
    final times = FeedTimeRange.values.where(
      (v) => v.name == json['timeRange'],
    );
    final reads = FeedReadRange.values.where(
      (v) => v.name == json['readRange'],
    );
    final media = strings(json['mediaTypes']);
    return FeedFilter(
      timeRange:
          times.firstOrNull ??
          (json['onlyToday'] == true ? FeedTimeRange.today : FeedTimeRange.all),
      readRange:
          reads.firstOrNull ??
          (json['onlyUnread'] == true
              ? FeedReadRange.unread
              : FeedReadRange.all),
      onlyBookmarked: json['onlyBookmarked'] == true,
      mediaTypes: ArticleMediaType.values
          .where((v) => media.contains(v.name))
          .toSet(),
      sourceKinds: strings(
        json['sourceKinds'],
      ).intersection({'standard', 'plugin'}),
      feedIds: strings(json['feedIds']),
      restrictFeedIds: json['restrictFeedIds'] is bool
          ? json['restrictFeedIds'] as bool
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'timeRange': timeRange.name,
    'readRange': readRange.name,
    'onlyBookmarked': onlyBookmarked,
    'mediaTypes': mediaTypes.map((v) => v.name).toList()..sort(),
    'sourceKinds': sourceKinds.toList()..sort(),
    'feedIds': feedIds.toList()..sort(),
    'restrictFeedIds': restrictFeedIds,
  };

  static bool _sameSet<T>(Set<T> a, Set<T> b) =>
      a.length == b.length && a.containsAll(b);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FeedFilter &&
          timeRange == other.timeRange &&
          readRange == other.readRange &&
          onlyBookmarked == other.onlyBookmarked &&
          restrictFeedIds == other.restrictFeedIds &&
          _sameSet(mediaTypes, other.mediaTypes) &&
          _sameSet(sourceKinds, other.sourceKinds) &&
          _sameSet(feedIds, other.feedIds);

  @override
  int get hashCode => Object.hash(
    timeRange,
    readRange,
    onlyBookmarked,
    restrictFeedIds,
    Object.hashAllUnordered(mediaTypes),
    Object.hashAllUnordered(sourceKinds),
    Object.hashAllUnordered(feedIds),
  );
}

/// UX prefs. LLM endpoints live in LlmProvider / LlmModel.
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.fontScale = 1.0,
    this.refreshMinutes = 30,
    this.autoRefresh = true,
    this.wifiOnly = false,
    this.notificationsEnabled = true,
    this.useMockFeed = true,
    this.commentTrigger = CommentTrigger.onOpenComments,
    this.feedFilter = const FeedFilter(),
    this.browserIncognito = false,
  });

  final ThemeMode themeMode;
  final double fontScale;
  final int refreshMinutes;
  final bool autoRefresh;
  final bool wifiOnly;
  final bool notificationsEnabled;
  final bool useMockFeed;
  final CommentTrigger commentTrigger;
  final FeedFilter feedFilter;

  /// In-app browser: do not persist cookies / login after the page closes.
  final bool browserIncognito;

  AppSettings copyWith({
    ThemeMode? themeMode,
    double? fontScale,
    int? refreshMinutes,
    bool? autoRefresh,
    bool? wifiOnly,
    bool? notificationsEnabled,
    bool? useMockFeed,
    CommentTrigger? commentTrigger,
    FeedFilter? feedFilter,
    bool? browserIncognito,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      fontScale: fontScale ?? this.fontScale,
      refreshMinutes: refreshMinutes ?? this.refreshMinutes,
      autoRefresh: autoRefresh ?? this.autoRefresh,
      wifiOnly: wifiOnly ?? this.wifiOnly,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      useMockFeed: useMockFeed ?? this.useMockFeed,
      commentTrigger: commentTrigger ?? this.commentTrigger,
      feedFilter: feedFilter ?? this.feedFilter,
      browserIncognito: browserIncognito ?? this.browserIncognito,
    );
  }
}

String llmProtocolLabel(LlmProtocol p) => switch (p) {
  LlmProtocol.openaiChatCompletions => 'OpenAI Chat Completions',
  LlmProtocol.openaiResponses => 'OpenAI Responses',
  LlmProtocol.anthropicMessages => 'Anthropic Messages',
};

String llmProtocolToDb(LlmProtocol p) => switch (p) {
  LlmProtocol.openaiChatCompletions => 'openai_chat',
  LlmProtocol.openaiResponses => 'openai_responses',
  LlmProtocol.anthropicMessages => 'anthropic_messages',
};

LlmProtocol llmProtocolFromDb(String v) => switch (v) {
  'openai_responses' => LlmProtocol.openaiResponses,
  'anthropic_messages' => LlmProtocol.anthropicMessages,
  _ => LlmProtocol.openaiChatCompletions,
};

String commentTriggerToDb(CommentTrigger t) => switch (t) {
  CommentTrigger.off => 'off',
  CommentTrigger.onBrowse => 'onBrowse',
  CommentTrigger.onOpenComments => 'onOpenComments',
};

CommentTrigger commentTriggerFromDb(String v) => switch (v) {
  'off' => CommentTrigger.off,
  'onBrowse' => CommentTrigger.onBrowse,
  _ => CommentTrigger.onOpenComments,
};
