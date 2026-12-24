import 'dart:convert';

import 'anime.dart';
import 'app_settings.dart';
import 'series_group.dart';
import 'wish_item.dart';

class AppData {
  const AppData({
    required this.animeList,
    required this.watchedEpisodes,
    required this.watchedMovies,
    required this.wishList,
    required this.dropped,
    required this.animeNotes,
    required this.droppedReasons,
    required this.animeSyncedAt,
    required this.seriesGroups,
    required this.unlinkedAnime,
    required this.lastSeenPatchVersion,
    required this.updatedAt,
    required this.backupVersion,
    required this.lastBackupAt,
    required this.settings,
  });

  factory AppData.empty() => AppData(
    animeList: const {},
    watchedEpisodes: const {},
    watchedMovies: const {},
    wishList: const {},
    dropped: const {},
    animeNotes: const {},
    droppedReasons: const {},
    animeSyncedAt: const {},
    seriesGroups: const {},
    unlinkedAnime: const {},
    lastSeenPatchVersion: '',
    updatedAt: DateTime.now(),
    backupVersion: 1,
    lastBackupAt: null,
    settings: AppSettings.defaults(),
  );

  final Map<String, Anime> animeList;
  final Map<String, bool> watchedEpisodes;
  final Map<String, bool> watchedMovies;
  final Map<String, WishItem> wishList;
  final Map<String, bool> dropped;
  final Map<String, String> animeNotes;
  final Map<String, String> droppedReasons;

  /// 작품별 마지막 회차 동기화 시각(ISO8601).
  final Map<String, String> animeSyncedAt;

  /// 사용자가 묶은 시리즈. 그룹 id -> 그룹.
  /// 작품 자체는 animeList에 그대로 있고 시청 기록 좌표도 바뀌지 않는다.
  final Map<String, SeriesGroup> seriesGroups;

  /// 묶음에서 일부러 뺀 작품. 제목이 같은 계열이어도 다시 자동으로 묶지
  /// 않는다. 사용자가 직접 다시 묶으면 여기서 빠진다.
  final Map<String, bool> unlinkedAnime;

  /// 사용자가 마지막으로 확인한 업데이트 안내 버전.
  final String lastSeenPatchVersion;
  final DateTime updatedAt;
  final int backupVersion;
  final DateTime? lastBackupAt;
  final AppSettings settings;

  AppData copyWith({
    Map<String, Anime>? animeList,
    Map<String, bool>? watchedEpisodes,
    Map<String, bool>? watchedMovies,
    Map<String, WishItem>? wishList,
    Map<String, bool>? dropped,
    Map<String, String>? animeNotes,
    Map<String, String>? droppedReasons,
    Map<String, String>? animeSyncedAt,
    Map<String, SeriesGroup>? seriesGroups,
    Map<String, bool>? unlinkedAnime,
    String? lastSeenPatchVersion,
    DateTime? updatedAt,
    int? backupVersion,
    DateTime? lastBackupAt,
    AppSettings? settings,
  }) => AppData(
    animeList: animeList ?? this.animeList,
    watchedEpisodes: watchedEpisodes ?? this.watchedEpisodes,
    watchedMovies: watchedMovies ?? this.watchedMovies,
    wishList: wishList ?? this.wishList,
    dropped: dropped ?? this.dropped,
    animeNotes: animeNotes ?? this.animeNotes,
    droppedReasons: droppedReasons ?? this.droppedReasons,
    animeSyncedAt: animeSyncedAt ?? this.animeSyncedAt,
    seriesGroups: seriesGroups ?? this.seriesGroups,
    unlinkedAnime: unlinkedAnime ?? this.unlinkedAnime,
    lastSeenPatchVersion: lastSeenPatchVersion ?? this.lastSeenPatchVersion,
    updatedAt: updatedAt ?? this.updatedAt,
    backupVersion: backupVersion ?? this.backupVersion,
    lastBackupAt: lastBackupAt ?? this.lastBackupAt,
    settings: settings ?? this.settings,
  );

  factory AppData.fromJson(Map<String, dynamic> json) {
    Map<String, Anime> animeMapFrom(dynamic value) =>
        (value as Map? ?? const {}).map(
          (key, item) => MapEntry(
            '$key',
            Anime.fromJson(Map<String, dynamic>.from(item as Map)),
          ),
        );
    Map<String, bool> boolMapFrom(dynamic value) => (value as Map? ?? const {})
        .map((key, item) => MapEntry('$key', item == true));
    Map<String, String> stringMapFrom(dynamic value) =>
        (value as Map? ?? const {}).map(
          (key, item) => MapEntry('$key', '$item'),
        );
    Map<String, WishItem> wishMapFrom(dynamic value) =>
        (value as Map? ?? const {}).map(
          (key, item) => MapEntry(
            '$key',
            WishItem.fromJson(Map<String, dynamic>.from(item as Map)),
          ),
        );
    return AppData(
      animeList: animeMapFrom(json['animeList']),
      watchedEpisodes: boolMapFrom(json['watchedEpisodes']),
      watchedMovies: boolMapFrom(json['watchedMovies']),
      wishList: wishMapFrom(json['wishList']),
      dropped: boolMapFrom(json['dropped']),
      animeNotes: stringMapFrom(json['animeNotes']),
      droppedReasons: stringMapFrom(json['droppedReasons']),
      animeSyncedAt: stringMapFrom(json['animeSyncedAt']),
      // 이 키가 없던 저장본과 백업도 그대로 열린다. 빈 묶음이 된다.
      seriesGroups: (json['seriesGroups'] as Map? ?? const {}).map((
        key,
        item,
      ) {
        final group = SeriesGroup.fromJson(
          Map<String, dynamic>.from(item as Map),
        );
        // 맵의 키와 그룹의 id가 어긋나면(손으로 고친 백업 등) 화면이
        // id로 찾을 때 그룹을 못 찾는다. 찾는 쪽이 쓰는 키에 맞춘다.
        return MapEntry(
          '$key',
          group.id == '$key' ? group : group.withId('$key'),
        );
      }),
      // 이 키가 없던 저장본은 뺀 작품이 없는 것으로 읽는다.
      unlinkedAnime: boolMapFrom(json['unlinkedAnime']),
      lastSeenPatchVersion: json['lastSeenPatchVersion'] as String? ?? '',
      updatedAt:
          DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now(),
      backupVersion: (json['backupVersion'] as num?)?.toInt() ?? 1,
      lastBackupAt: DateTime.tryParse(json['lastBackupAt'] as String? ?? ''),
      settings: AppSettings.fromJson(
        json['settings'] is Map
            ? Map<String, dynamic>.from(json['settings'] as Map)
            : null,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'animeList': animeList.map((key, value) => MapEntry(key, value.toJson())),
    'watchedEpisodes': watchedEpisodes,
    'watchedMovies': watchedMovies,
    'wishList': wishList.map((key, value) => MapEntry(key, value.toJson())),
    'dropped': dropped,
    'animeNotes': animeNotes,
    'droppedReasons': droppedReasons,
    'animeSyncedAt': animeSyncedAt,
    'seriesGroups': seriesGroups.map(
      (key, value) => MapEntry(key, value.toJson()),
    ),
    'unlinkedAnime': unlinkedAnime,
    'lastSeenPatchVersion': lastSeenPatchVersion,
    'updatedAt': updatedAt.toIso8601String(),
    'backupVersion': backupVersion,
    'lastBackupAt': lastBackupAt?.toIso8601String(),
    'settings': settings.toJson(),
  };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());
}
