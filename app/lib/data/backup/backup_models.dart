import 'dart:convert';

/// The text-only library backup (user request 2026-12-03): ONE JSON file
/// holding library / favorites / categories / reading history + progress
/// / settings. No images, no page lists, no downloads — covers and pages
/// download again from the stored source URLs after an import.
///
/// Pure model + codec: no DB, no platform — the whole round trip is
/// unit-testable. [BackupRepo] reads/writes the database around it.
const String backupFormat = 'starcodex-backup';
const int backupVersion = 1;

class BackupLink {
  const BackupLink({
    required this.sourceId,
    required this.url,
    this.sourceTitle,
    this.coverUrl,
    this.lastChapterNumber,
    this.lastUpdatedAt,
  });

  final String sourceId;
  final String url;
  final String? sourceTitle;
  final String? coverUrl;
  final double? lastChapterNumber;
  final int? lastUpdatedAt;

  Map<String, Object?> toJson() => {
    'source': sourceId,
    'url': url,
    if (sourceTitle != null) 'title': sourceTitle,
    if (coverUrl != null) 'cover': coverUrl,
    if (lastChapterNumber != null) 'chapter': lastChapterNumber,
    if (lastUpdatedAt != null) 'updated': lastUpdatedAt,
  };

  static BackupLink fromJson(Map<String, Object?> j) => BackupLink(
    sourceId: j['source'] as String,
    url: j['url'] as String,
    sourceTitle: j['title'] as String?,
    coverUrl: j['cover'] as String?,
    lastChapterNumber: (j['chapter'] as num?)?.toDouble(),
    lastUpdatedAt: (j['updated'] as num?)?.toInt(),
  );
}

/// A chapter that carries reading state (progress and/or history).
class BackupChapter {
  const BackupChapter({
    required this.sourceId,
    required this.number,
    required this.url,
    this.title,
    this.uploadedAt,
    this.pageIndex = 0,
    this.completed = false,
    this.readAt,
    this.timesRead,
    this.hadProgress = false,
  });

  final String sourceId;
  final double number;
  final String url;
  final String? title;
  final int? uploadedAt;
  final int pageIndex;
  final bool completed;
  final int? readAt;

  /// Only when the chapter was ever FINISHED (reading_history row).
  final int? timesRead;

  /// A read_progress row existed (export side) — even a bare "started"
  /// marker (page 0, not completed, no finish time).
  final bool hadProgress;

  Map<String, Object?> toJson() => {
    'source': sourceId,
    'no': number,
    'url': url,
    if (title != null) 'title': title,
    if (uploadedAt != null) 'at': uploadedAt,
    if (pageIndex != 0) 'page': pageIndex,
    'done': completed,
    if (readAt != null) 'read': readAt,
    if (timesRead != null) 'times': timesRead,
    // A bare "started" marker has no other visible field.
    if (hadProgress && pageIndex == 0 && !completed && readAt == null)
      'started': true,
  };

  static BackupChapter fromJson(Map<String, Object?> j) => BackupChapter(
    sourceId: j['source'] as String,
    number: (j['no'] as num).toDouble(),
    url: j['url'] as String,
    title: j['title'] as String?,
    uploadedAt: (j['at'] as num?)?.toInt(),
    pageIndex: (j['page'] as num?)?.toInt() ?? 0,
    completed: j['done'] == true,
    readAt: (j['read'] as num?)?.toInt(),
    timesRead: (j['times'] as num?)?.toInt(),
    hadProgress: j['done'] == true ||
        j['page'] != null ||
        j['read'] != null ||
        j['started'] == true,
  );
}

class BackupSeries {
  const BackupSeries({
    required this.title,
    this.originalTitle,
    this.type,
    this.status,
    this.description,
    this.tags = const [],
    this.inLibrary = false,
    this.favorite = 0,
    this.addedAt,
    this.lastSeenAt = 0,
    this.categories = const [],
    this.links = const [],
    this.chapters = const [],
    this.lastRead,
  });

  final String title;
  final String? originalTitle;
  final String? type;
  final String? status;
  final String? description;
  final List<String> tags;

  final bool inLibrary;

  /// Favorite ladder: 0 none, 1 favorite, 2 super.
  final int favorite;
  final int? addedAt;
  final int lastSeenAt;
  final List<String> categories;
  final List<BackupLink> links;
  final List<BackupChapter> chapters;

  /// (sourceId, number) of the chapter the library row points at.
  final (String, double)? lastRead;

  Map<String, Object?> toJson() => {
    'title': title,
    if (originalTitle != null) 'original': originalTitle,
    if (type != null) 'type': type,
    if (status != null) 'status': status,
    if (description != null && description!.isNotEmpty) 'desc': description,
    if (tags.isNotEmpty) 'tags': tags,
    if (inLibrary) 'library': favorite,
    if (addedAt != null) 'added': addedAt,
    if (lastSeenAt != 0) 'seen': lastSeenAt,
    if (categories.isNotEmpty) 'categories': categories,
    if (links.isNotEmpty) 'links': [for (final l in links) l.toJson()],
    if (chapters.isNotEmpty) 'chapters': [for (final c in chapters) c.toJson()],
    if (lastRead != null) 'lastRead': [lastRead!.$1, lastRead!.$2],
  };

  static BackupSeries fromJson(Map<String, Object?> j) {
    (String, double)? lastRead;
    final lr = j['lastRead'];
    if (lr is List && lr.length == 2 && lr[0] is String && lr[1] is num) {
      lastRead = (lr[0] as String, (lr[1] as num).toDouble());
    }
    return BackupSeries(
      title: j['title'] as String,
      originalTitle: j['original'] as String?,
      type: j['type'] as String?,
      status: j['status'] as String?,
      description: j['desc'] as String?,
      tags: [if (j['tags'] is List) for (final t in j['tags'] as List) '$t'],
      inLibrary: j['library'] is num,
      favorite: (j['library'] as num?)?.toInt() ?? 0,
      addedAt: (j['added'] as num?)?.toInt(),
      lastSeenAt: (j['seen'] as num?)?.toInt() ?? 0,
      categories: [
        if (j['categories'] is List)
          for (final c in j['categories'] as List) '$c',
      ],
      links: [
        if (j['links'] is List)
          for (final l in j['links'] as List)
            if (l is Map) BackupLink.fromJson(Map<String, Object?>.from(l)),
      ],
      chapters: [
        if (j['chapters'] is List)
          for (final c in j['chapters'] as List)
            if (c is Map) BackupChapter.fromJson(Map<String, Object?>.from(c)),
      ],
      lastRead: lastRead,
    );
  }
}

class BackupData {
  const BackupData({
    required this.appVersion,
    required this.exportedAt,
    required this.settings,
    required this.categories,
    required this.series,
  });

  final String appVersion;
  final int exportedAt;
  final Map<String, String> settings;
  final List<String> categories;
  final List<BackupSeries> series;

  String encode() => const JsonEncoder.withIndent(' ').convert({
    'format': backupFormat,
    'version': backupVersion,
    'app': appVersion,
    'exportedAt': exportedAt,
    'settings': settings,
    'categories': categories,
    'series': [for (final s in series) s.toJson()],
  });

  /// Throws [BackupFormatException] for anything that is not a backup of
  /// this app (wrong format, unreadable JSON, a NEWER version).
  static BackupData decode(String text) {
    Object? raw;
    try {
      raw = jsonDecode(text);
    } on FormatException catch (e) {
      throw BackupFormatException('not JSON: ${e.message}');
    }
    if (raw is! Map) {
      throw const BackupFormatException('not a backup file');
    }
    final j = Map<String, Object?>.from(raw);
    if (j['format'] != backupFormat) {
      throw const BackupFormatException('not a Star Codex backup file');
    }
    final version = j['version'];
    if (version is! num || version.toInt() < 1) {
      throw const BackupFormatException('backup has no version');
    }
    if (version.toInt() > backupVersion) {
      throw BackupFormatException(
        'backup version ${version.toInt()} is newer than this app '
        'understands ($backupVersion)',
      );
    }
    final settings = <String, String>{};
    final s = j['settings'];
    if (s is Map) {
      s.forEach((k, v) => settings['$k'] = '$v');
    }
    final list = j['series'];
    return BackupData(
      appVersion: '${j['app'] ?? ''}',
      exportedAt: (j['exportedAt'] as num?)?.toInt() ?? 0,
      settings: settings,
      categories: [
        if (j['categories'] is List)
          for (final c in j['categories'] as List) '$c',
      ],
      series: [
        if (list is List)
          for (final item in list)
            if (item is Map)
              BackupSeries.fromJson(Map<String, Object?>.from(item)),
      ],
    );
  }
}

class BackupFormatException implements Exception {
  const BackupFormatException(this.message);
  final String message;

  @override
  String toString() => 'BackupFormatException: $message';
}
