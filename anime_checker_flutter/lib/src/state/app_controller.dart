import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:share_plus/share_plus.dart';

import '../core/format/date_text.dart';
import '../data/local/local_repository.dart';
import '../data/models/models.dart';
import '../data/patch_notes.dart';
import '../data/remote/api_client.dart';
import 'anime_mutation.dart' as mutate;
import 'anime_query.dart' as query;
import 'episode_sync.dart' as sync;
import 'season_migration.dart' as migration;
import 'series_query.dart' as series;

final localRepositoryProvider = Provider<LocalRepository>(
  (ref) => LocalRepository(),
);
final apiClientProvider = Provider<AnimeApiClient>((ref) => AnimeApiClient());

final appControllerProvider = ChangeNotifierProvider<AppController>((ref) {
  return AppController(
    ref.read(localRepositoryProvider),
    ref.read(apiClientProvider),
  );
});

/// 앱 전체가 공유하는 상태를 들고, 저장과 화면 갱신을 맡는다.
/// 계산은 anime_query, 데이터 변경은 anime_mutation, 회차 갱신 규칙은
/// episode_sync에 있고 여기서는 그 결과를 저장하고 알리는 일만 한다.
class AppController extends ChangeNotifier {
  AppController(this._localRepository, this._apiClient);

  final LocalRepository _localRepository;
  final AnimeApiClient _apiClient;

  AppData data = AppData.empty();
  List<Anime> searchResults = const [];
  List<Anime> newAnime = const [];
  List<NewsArticle> news = const [];
  bool ready = false;
  bool busy = false;

  /// 실패한 화면끼리 메시지를 덮어쓰지 않도록 따로 둔다.
  String? error;
  String? searchError;
  String? newAnimeError;
  String? newsError;
  bool newAnimeLoading = false;
  bool newsLoading = false;
  bool episodeSyncing = false;

  /// 보관함 전체 다시 받기 진행 상태.
  bool refreshingAll = false;
  int refreshAllDone = 0;
  int refreshAllTotal = 0;
  bool _cancelRefreshAll = false;
  String newAnimeBasis = '';
  String newsBasis = '';

  bool get apiConfigured => _apiClient.isConfigured;

  AppSettings get settings => data.settings;

  Future<void> load() async {
    busy = true;
    notifyListeners();
    try {
      data = await _localRepository.load();
      ready = true;
      error = null;
    } catch (e) {
      error = '$e';
      ready = true;
    } finally {
      busy = false;
      notifyListeners();
    }
    // 회차 갱신은 네트워크를 여러 번 타므로 앱 진입을 막지 않고 뒤에서 돌린다.
    _episodeSyncTask = syncAiringEpisodes();
    unawaited(_episodeSyncTask!);
  }

  // --- 조회 -----------------------------------------------------------------

  List<Anime> get allAnime => query.allAnime(data);

  List<Anime> get libraryAnime => query.libraryAnime(data);

  List<Anime> get droppedAnime => query.droppedAnime(data);

  List<WishItem> get wishItems => query.wishItems(data);

  List<EpisodeTarget> get todayTargets => query.todayTargets(data);

  Map<String, List<Anime>> get scheduleByWeekday =>
      query.scheduleByWeekday(data);

  /// 시험에서 날짜를 고정하려고 둔 입구. 화면은 위의 getter를 쓴다.
  Map<String, List<Anime>> scheduleByWeekdayAt(DateTime now) =>
      query.scheduleByWeekday(data, now: now);

  String normalizedWeekday(String value) => query.normalizedWeekday(value);

  String inferredCurrentWeekday(Anime anime) =>
      query.inferredCurrentWeekday(anime);

  String animeStatusLabel(Anime anime) => query.animeStatusLabel(anime);

  bool isDropped(String animeId) => query.isDropped(data, animeId);

  bool isWished(String animeId) => query.isWished(data, animeId);

  bool isInLibrary(String animeId) => query.isInLibrary(data, animeId);

  String episodeKey(String animeId, int seasonNumber, int episodeNumber) =>
      query.episodeKey(animeId, seasonNumber, episodeNumber);

  bool isEpisodeWatched(String animeId, int seasonNumber, int episodeNumber) =>
      query.isEpisodeWatched(data, animeId, seasonNumber, episodeNumber);

  bool isMovieWatched(String movieId) =>
      query.isMovieWatched(data, query.movieWatchKey(movieId));

  int watchedCount(Anime anime) => query.watchedCount(data, anime);

  int watchedCountForSeason(Anime anime, AnimeSeason season) =>
      query.watchedCountForSeason(data, anime, season);

  int totalEpisodeCount(Anime anime) => query.totalEpisodeCount(anime);

  String progressLabel(Anime anime) => query.progressLabel(data, anime);

  bool isOnAirThisWeek(Anime anime) => query.isOnAirThisWeek(anime);

  String latestWatchLabel(Anime anime) => query.latestWatchLabel(data, anime);

  double progressRatio(Anime anime) => query.progressRatio(data, anime);

  String animeNote(String animeId) => query.animeNote(data, animeId);

  String droppedReason(String animeId) => query.droppedReason(data, animeId);

  BackupSummary summarize(AppData target) => query.summarize(target);

  DataDiagnostics diagnostics() => query.diagnostics(data);

  // --- 회차 갱신 ------------------------------------------------------------

  Future<void>? _episodeSyncTask;

  /// 뒤에서 돌고 있는 회차 갱신이 끝날 때까지 기다린다(없으면 즉시 완료).
  Future<void> get pendingEpisodeSync async => _episodeSyncTask;

  /// 업데이트 후 아직 안 본 안내가 있으면 그 내용을, 없으면 null.
  /// 보관함도 시청 기록도 없으면 앱을 막 설치한 사람이다. 그런 사람에게
  /// '무엇을 고쳤다'는 목록을 첫 화면으로 보여주지 않는다.
  PatchNote? get pendingPatchNote => patchNoteToShow(
    data.lastSeenPatchVersion,
    hasHistory: data.animeList.isNotEmpty || data.watchedEpisodes.isNotEmpty,
  );

  /// 안내를 봤다고 기록해 다음부터는 뜨지 않게 한다.
  Future<void> markPatchNoteSeen(String version) async {
    if (data.lastSeenPatchVersion == version) return;
    await _commit(data.copyWith(lastSeenPatchVersion: version));
  }

  /// 보관함의 모든 작품 정보를 처음부터 다시 받는다.
  ///
  /// 완결작은 자동 갱신 대상이 아니라서, 기수가 뭉쳐 있던 작품을 나누려면
  /// 이렇게 한 번 훑어야 한다. 시청 기록은 새 좌표로 옮겨진다.
  Future<void> refreshAllAnimeDetails() async {
    if (!_apiClient.isConfigured || refreshingAll || episodeSyncing) return;
    final targets = allAnime
        .where((anime) => !anime.isMovie && !anime.id.startsWith('movie-'))
        .toList();
    if (targets.isEmpty) return;

    refreshingAll = true;
    _cancelRefreshAll = false;
    refreshAllDone = 0;
    refreshAllTotal = targets.length;
    notifyListeners();

    final now = DateTime.now();
    final updated = <String, Anime>{};
    var watched = data.watchedEpisodes;
    final migratedIds = <String>{};
    try {
      for (final anime in targets) {
        if (_cancelRefreshAll) break;
        try {
          final fetched = await _apiClient.fetchAnime(anime.id);
          if (fetched != null && fetched.seasons.isNotEmpty) {
            final merged = sync.mergeEpisodes(anime, fetched);
            final nextWatched = migration.migrateWatchedEpisodes(
              animeId: anime.id,
              watchedEpisodes: watched,
              before: anime.seasons,
              after: merged.seasons,
            );
            // 좌표가 안 바뀌면 같은 객체가 돌아온다. 바뀐 작품만 기억한다.
            if (!identical(nextWatched, watched)) migratedIds.add(anime.id);
            watched = nextWatched;
            updated[anime.id] = merged;
          }
        } catch (_) {
          // 한 작품이 실패해도 나머지는 계속 받는다.
        }
        refreshAllDone += 1;
        notifyListeners();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
      if (updated.isNotEmpty) {
        await _commit(
          _withUpdatedAnime(updated, now).copyWith(
            watchedEpisodes: _mergeMigratedWatched(watched, migratedIds),
          ),
        );
      }
    } finally {
      refreshingAll = false;
      notifyListeners();
    }
  }

  /// 진행 중인 전체 다시 받기를 멈춘다. 지금까지 받은 내용은 그대로 저장된다.
  void cancelRefreshAll() {
    _cancelRefreshAll = true;
  }

  /// 방영 중인 작품의 새 화(제목/방영일)를 프록시에서 다시 받아온다.
  /// 새 화는 매주 나오는데 저장된 상세는 추가 시점에서 멈춰 있어 갱신이 필요하다.
  Future<void> syncAiringEpisodes({bool force = false}) async {
    if (!_apiClient.isConfigured || episodeSyncing) return;
    final now = DateTime.now();
    final targets =
        libraryAnime
            .where((anime) => !anime.isMovie && !anime.id.startsWith('movie-'))
            .where(
              (anime) => isAnimeCurrentlyAiring(
                anime.firstAirDate,
                status: anime.status,
              ),
            )
            .where(
              (anime) => force || sync.needsEpisodeSync(data, anime.id, now),
            )
            .toList()
          // 오래 갱신되지 않은 작품부터 처리해 특정 작품만 계속 밀리지 않게 한다.
          ..sort(
            (a, b) => sync
                .lastSyncedAt(data, a.id)
                .compareTo(sync.lastSyncedAt(data, b.id)),
          );
    final batch = targets.take(12).toList();
    if (batch.isEmpty) return;

    episodeSyncing = true;
    notifyListeners();
    final updated = <String, Anime>{};
    var watched = data.watchedEpisodes;
    final migratedIds = <String>{};
    try {
      for (final anime in batch) {
        try {
          final fetched = await _apiClient.fetchAnime(anime.id);
          if (fetched != null) {
            final merged = sync.mergeEpisodes(anime, fetched);
            // 기수가 재편됐으면 시청 기록도 새 좌표로 옮긴다.
            final nextWatched = migration.migrateWatchedEpisodes(
              animeId: anime.id,
              watchedEpisodes: watched,
              before: anime.seasons,
              after: merged.seasons,
            );
            // 좌표가 안 바뀌면 같은 객체가 돌아온다. 바뀐 작품만 기억한다.
            if (!identical(nextWatched, watched)) migratedIds.add(anime.id);
            watched = nextWatched;
            updated[anime.id] = merged;
          }
        } catch (_) {
          // 한 작품이 실패해도 나머지는 계속 갱신한다.
        }
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
      if (updated.isNotEmpty) {
        await _commit(
          _withUpdatedAnime(updated, now).copyWith(
            watchedEpisodes: _mergeMigratedWatched(watched, migratedIds),
          ),
        );
      }
    } finally {
      episodeSyncing = false;
      notifyListeners();
    }
  }

  /// 갱신이 도는 10~30초 사이에 사용자가 보관함을 바꿀 수 있다.
  /// 시작 시점 사본으로 통째로 덮지 말고, 받아온 작품만 지금 데이터에 얹는다.
  AppData _withUpdatedAnime(Map<String, Anime> updated, DateTime syncedTime) {
    final list = Map<String, Anime>.from(data.animeList);
    final syncedAt = Map<String, String>.from(data.animeSyncedAt);
    updated.forEach((animeId, anime) {
      // 갱신 중에 지운 작품은 되살리지 않는다.
      if (!list.containsKey(animeId)) return;
      list[animeId] = anime;
      syncedAt[animeId] = syncedTime.toIso8601String();
    });
    return mutate.withSyncedAnime(data, list, syncedAt);
  }

  /// 갱신이 도는 10~30초 사이에 사용자가 화를 체크할 수 있다.
  /// 시작 시점 사본으로 통째로 덮으면 그 체크가 사라지므로,
  /// 좌표가 바뀐 작품의 기록만 지금 데이터에 얹는다.
  Map<String, bool> _mergeMigratedWatched(
    Map<String, bool> migrated,
    Set<String> migratedIds,
  ) {
    if (migratedIds.isEmpty) return data.watchedEpisodes;
    final next = Map<String, bool>.from(data.watchedEpisodes);
    for (final animeId in migratedIds) {
      final prefix = '$animeId:';
      next.removeWhere((key, value) => key.startsWith(prefix));
      migrated.forEach((key, value) {
        if (key.startsWith(prefix)) next[key] = value;
      });
    }
    return next;
  }

  Future<void> refreshAnimeDetail(String animeId) async {
    final current = data.animeList[animeId];
    if (current == null || current.id.startsWith('movie-')) return;
    final fetched = await _apiClient.fetchAnime(animeId);
    if (fetched == null) return;
    final next = current.seasons.isEmpty
        ? fetched.copyWith(dropped: current.dropped)
        : sync.mergeEpisodes(current, fetched);
    final migrated = migration.migrateWatchedEpisodes(
      animeId: animeId,
      watchedEpisodes: data.watchedEpisodes,
      before: current.seasons,
      after: next.seasons,
    );
    await _commit(
      mutate
          .withAnimeDetail(data, animeId, next)
          .copyWith(watchedEpisodes: migrated),
    );
  }

  /// 상세 화면을 열기 전에 보여줄 정보를 준비한다. 저장본이 있으면 그대로 쓴다.
  Future<Anime> previewAnimeDetail(Anime anime) async {
    final stored = data.animeList[anime.id];
    if (stored != null &&
        (stored.seasons.isNotEmpty || stored.movies.isNotEmpty)) {
      return stored;
    }
    if (anime.id.startsWith('movie-') ||
        anime.seasons.isNotEmpty ||
        anime.movies.isNotEmpty) {
      return anime;
    }
    try {
      return await _apiClient.fetchAnime(anime.id) ?? anime;
    } catch (_) {
      return anime;
    }
  }

  // --- 검색·신작·소식 --------------------------------------------------------

  Future<void> search(String text) async {
    final keyword = text.trim();
    if (keyword.isEmpty) {
      searchResults = const [];
      searchError = null;
      notifyListeners();
      return;
    }
    busy = true;
    notifyListeners();
    try {
      final localResults = query.searchLocal(data, keyword);
      if (_apiClient.isConfigured) {
        final remoteResults = await _apiClient.search(keyword);
        searchResults = query.mergeAnimeResults(localResults, remoteResults);
      } else {
        searchResults = localResults;
      }
      searchError = null;
    } catch (e) {
      searchError = _friendlyError(e);
      searchResults = query.searchLocal(data, keyword);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> ensureNewAnimeLoaded() async {
    if (newAnime.isNotEmpty || newAnimeLoading) return;
    await refreshNewAnime();
  }

  Future<void> refreshNewAnime() async {
    newAnimeLoading = true;
    notifyListeners();
    try {
      newAnime = await _apiClient.fetchNewAnime();
      newAnimeBasis = nowBasisText();
      newAnimeError = null;
    } catch (e) {
      newAnimeError = _friendlyError(e);
    } finally {
      newAnimeLoading = false;
      notifyListeners();
    }
  }

  Future<void> ensureNewsLoaded() async {
    if (news.isNotEmpty || newsLoading) return;
    await refreshNews();
  }

  Future<void> refreshNews() async {
    newsLoading = true;
    notifyListeners();
    try {
      news = await _apiClient.fetchNews();
      newsBasis = nowBasisText();
      newsError = null;
    } catch (e) {
      newsError = _friendlyError(e);
    } finally {
      newsLoading = false;
      notifyListeners();
    }
  }

  // --- 보관함 ---------------------------------------------------------------

  /// 회차 정보가 없는 작품은 추가하면서 상세를 한 번 받아온다.
  Future<void> addAnime(Anime anime) async {
    var stored = anime.copyWith(dropped: false);
    if (anime.seasons.isEmpty && !anime.id.startsWith('movie-')) {
      try {
        stored =
            (await _apiClient.fetchAnime(anime.id))?.copyWith(dropped: false) ??
            stored;
      } catch (_) {
        stored = anime.copyWith(dropped: false);
      }
    }
    await _commit(mutate.withAnimeAdded(data, anime.id, stored));
  }

  /// 시리즈 칸을 통째로 보관함에 넣는다. 안에 든 TV 작품과, 그 상세에 딸린
  /// 극장판까지 각각 한 작품으로 들어간다. 시청 기록은 넣은 뒤에 보관함에서
  /// 작품마다 남긴다.
  ///
  /// 작품마다 addAnime을 부르면 저장도 그 수만큼 일어난다. 중간에 끊기면
  /// 반만 들어간 보관함이 남으므로, 다 모은 뒤 한 번에 저장한다.
  Future<void> addSeries(List<Anime> members) async {
    final targets = [
      for (final anime in members)
        if (!isInLibrary(anime.id)) anime,
    ];
    if (targets.isEmpty) return;

    // 하나씩 기다리면 8편짜리 시리즈에서 눈에 띄게 느리다.
    final fetched = await Future.wait(targets.map(_fetchForLibrary));

    var next = data;
    final seen = <String>{};
    for (final anime in fetched) {
      if (!seen.add(anime.id)) continue;
      next = mutate.withAnimeAdded(next, anime.id, anime);
      // TMDB는 극장판을 TV에 이어 주지 않아 검색에도 안 나온다. 상세를
      // 가져온 김에 딸려 온 극장판을 같이 넣는다. 여러 기수가 같은 극장판을
      // 가리키는 일이 흔해서 seen으로 거른다.
      for (final movie in anime.movies) {
        final id = 'movie-${movie.id}';
        if (!seen.add(id) || isInLibrary(id)) continue;
        next = mutate.withAnimeAdded(next, id, _movieAsAnime(id, movie));
      }
    }
    await _commit(next);
  }

  /// 보관함에 넣을 꼴로 상세를 채운다. 실패하면 검색에서 받은 값 그대로 둔다.
  Future<Anime> _fetchForLibrary(Anime anime) async {
    if (anime.seasons.isNotEmpty || anime.id.startsWith('movie-')) {
      return anime.copyWith(dropped: false);
    }
    try {
      return (await _apiClient.fetchAnime(
            anime.id,
          ))?.copyWith(dropped: false) ??
          anime.copyWith(dropped: false);
    } catch (_) {
      return anime.copyWith(dropped: false);
    }
  }

  /// 상세에 딸린 극장판을 보관함에 놓을 한 작품으로 바꾼다.
  /// id의 'movie-'는 Anime.fromJson이 극장판으로 알아보는 표시이기도 하다.
  Anime _movieAsAnime(String id, AnimeMovie movie) => Anime(
    id: id,
    title: movie.title,
    originalTitle: '',
    posterUrl: movie.posterUrl,
    genres: const [],
    // 새 화로 들어온 극장판과 같은 말을 쓴다.
    status: '영화',
    weekday: '',
    firstAirDate: movie.releaseDate,
    seasons: const [],
    movies: const [],
    dropped: false,
    isMovie: true,
  );

  Future<void> deleteAnime(String animeId) async {
    await _commit(mutate.withAnimeRemoved(data, animeId));
  }

  Future<void> toggleDropped(String animeId) async {
    final anime = data.animeList[animeId];
    if (anime == null) return;
    await _commit(mutate.withDroppedToggled(data, animeId, anime));
  }

  Future<void> setAnimeNote(String animeId, String note) async {
    if (!data.animeList.containsKey(animeId)) return;
    await _commit(mutate.withAnimeNote(data, animeId, note));
  }

  Future<void> setDroppedReason(String animeId, String reason) async {
    if (!data.animeList.containsKey(animeId)) return;
    await _commit(mutate.withDroppedReason(data, animeId, reason));
  }

  Future<void> setEpisodeWatched(
    Anime anime,
    AnimeSeason season,
    Episode episode,
    bool watched,
  ) async {
    await _commit(
      mutate.withEpisodeWatched(data, anime, season, episode, watched),
    );
  }

  /// [movieId]는 TV 상세의 극장판 id든 보관함 극장판의 'movie-…' id든 된다.
  Future<void> toggleMovieWatched(String movieId) async {
    await _commit(
      mutate.withMovieWatchedToggled(data, query.movieWatchKey(movieId)),
    );
  }

  // --- 찜 -------------------------------------------------------------------

  Future<void> addWish(Anime anime) async {
    if (isInLibrary(anime.id)) return;
    await _commit(mutate.withWishAdded(data, anime));
  }

  Future<void> toggleWish(Anime anime) async {
    if (isWished(anime.id)) {
      await removeWish(anime.id);
    } else {
      await addWish(anime);
    }
  }

  Future<void> removeWish(String animeId) async {
    await _commit(mutate.withWishRemoved(data, animeId));
  }

  Future<void> addWishToLibrary(WishItem item) async {
    await addAnime(
      Anime(
        id: item.id,
        title: item.title,
        originalTitle: '',
        posterUrl: item.posterUrl,
        genres: item.genres,
        status: '정보 확인 중',
        weekday: '',
        firstAirDate: item.firstAirDate,
        seasons: const [],
        movies: const [],
        dropped: false,
      ),
    );
  }

  // --- 시리즈 묶음 ----------------------------------------------------------

  List<series.SeriesEntry> foldIntoSeries(List<Anime> items) =>
      series.foldIntoSeries(data, items);

  List<series.SeriesEntry> foldSearchResults(List<Anime> items) =>
      series.foldSearchResults(data, items);

  SeriesGroup? groupOf(String animeId) => series.groupOf(data, animeId);

  List<Anime> groupMainAnime(SeriesGroup group) =>
      series.groupMainAnime(data, group);

  List<Anime> groupSideAnime(SeriesGroup group) =>
      series.groupSideAnime(data, group);

  ({int watched, int total}) groupProgress(SeriesGroup group) =>
      series.groupProgress(data, group);

  ({int watched, int total}) animeProgress(List<Anime> items) =>
      series.animeProgress(data, items);

  String groupStatusLabel(List<Anime> members) =>
      series.groupStatusLabel(members);

  List<Anime> suggestSeriesMates(Anime anime) =>
      series.suggestSeriesMates(data, anime);

  /// 기준 작품과 다른 작품을 한 시리즈로 잇는다.
  ///
  /// 둘을 한 번에 넣는다. 하나씩 넣으면 멤버가 한 개뿐인 중간 상태가 생기고,
  /// 그 상태는 묶음이 아니라서 저장할 때 지워진다. 그래서 두 번째 작품이
  /// 이어받을 그룹이 사라진다.
  ///
  /// 작품은 animeList에 그대로 남고 시청 기록 좌표도 바뀌지 않는다.
  Future<String> linkSeries({
    required String anchorId,
    required String otherId,
    bool otherIsSide = false,
    String? groupId,
    String? newTitle,
  }) async {
    final next = Map<String, SeriesGroup>.from(data.seriesGroups);
    // 다른 그룹에 들어 있던 작품이면 먼저 뺀다. 두 곳에 동시에 있을 수 없다.
    next.updateAll((key, group) => group.without(otherId));
    final id = groupId ?? 'g${DateTime.now().microsecondsSinceEpoch}';
    var group =
        next[id] ??
        SeriesGroup(
          id: id,
          title: newTitle ?? data.animeList[anchorId]?.title ?? '새 시리즈',
        );
    if (!group.contains(anchorId)) {
      group = group.with_(anchorId, asSide: false);
    }
    next[id] = group.with_(otherId, asSide: otherIsSide);
    await _commit(
      data.copyWith(
        seriesGroups: _withoutEmpty(next),
        // 직접 묶었으니 자동 묶기에서 빼 둔 기록은 푼다.
        unlinkedAnime: _relinked([anchorId, otherId]),
      ),
    );
    return id;
  }

  /// 제목으로 짐작해 보여 주던 칸을 그대로 묶음으로 저장한다.
  ///
  /// [linkSeries]를 멤버 수만큼 부르면 저장도 그만큼 일어나고, 중간에 멤버가
  /// 하나뿐인 상태가 끼어 그룹이 지워진다. 한 번에 넣고 한 번 저장한다.
  /// [groupId]를 주면 그 묶음에 이어 넣어, 사용자가 붙인 이름과 본편·외전
  /// 구분이 남는다.
  Future<String> linkSeriesAll({
    required List<String> animeIds,
    required String title,
    String? groupId,
  }) async {
    if (animeIds.length < 2) return groupId ?? '';
    final next = Map<String, SeriesGroup>.from(data.seriesGroups);
    // 다른 묶음에 들어 있던 작품이면 먼저 뺀다. 두 곳에 동시에 있을 수 없다.
    next.updateAll(
      (key, group) => key == groupId
          ? group
          : animeIds.fold(group, (acc, id) => acc.without(id)),
    );
    final id = groupId ?? 'g${DateTime.now().microsecondsSinceEpoch}';
    var group = next[id] ?? SeriesGroup(id: id, title: title);
    for (final animeId in animeIds) {
      if (group.contains(animeId)) continue;
      group = group.with_(animeId, asSide: false);
    }
    next[id] = group;
    await _commit(
      data.copyWith(
        seriesGroups: _withoutEmpty(next),
        unlinkedAnime: _relinked(animeIds),
      ),
    );
    return id;
  }

  /// 이미 묶인 작품을 본편과 외전 사이에서 옮긴다.
  Future<void> moveInSeries({
    required String animeId,
    required String groupId,
    required bool asSide,
  }) async {
    final group = data.seriesGroups[groupId];
    if (group == null) return;
    final next = Map<String, SeriesGroup>.from(data.seriesGroups);
    next[groupId] = group.with_(animeId, asSide: asSide);
    await _commit(data.copyWith(seriesGroups: next));
  }

  /// 작품을 시리즈에서 뺀다. 그룹이 비면 그룹 자체가 사라진다.
  ///
  /// 뺀 작품은 기억해 둔다. 안 그러면 제목 앞부분이 같다는 이유로 다음
  /// 화면에서 그 묶음에 다시 자동으로 합쳐져, 뺀 것이 되살아난다.
  Future<void> removeFromSeries(String animeId) async {
    final next = Map<String, SeriesGroup>.from(data.seriesGroups);
    next.updateAll((key, group) => group.without(animeId));
    await _commit(
      data.copyWith(
        seriesGroups: _withoutEmpty(next),
        unlinkedAnime: {...data.unlinkedAnime, animeId: true},
      ),
    );
  }

  /// 자동 묶기에서 빼 둔 기록에서 [animeIds]를 지운 것.
  Map<String, bool> _relinked(List<String> animeIds) => {
    for (final entry in data.unlinkedAnime.entries)
      if (!animeIds.contains(entry.key)) entry.key: entry.value,
  };

  Future<void> renameSeries(String groupId, String title) async {
    final group = data.seriesGroups[groupId];
    if (group == null || title.trim().isEmpty) return;
    final next = Map<String, SeriesGroup>.from(data.seriesGroups);
    next[groupId] = group.copyWith(title: title.trim());
    await _commit(data.copyWith(seriesGroups: next));
  }

  /// 작품 하나짜리 그룹은 묶음이 아니다. 비거나 하나만 남으면 지운다.
  Map<String, SeriesGroup> _withoutEmpty(Map<String, SeriesGroup> groups) => {
    for (final entry in groups.entries)
      if (entry.value.allIds.length > 1) entry.key: entry.value,
  };

  // --- 설정·백업 ------------------------------------------------------------

  Future<void> updateSettings(AppSettings settings) async {
    await _commit(data.copyWith(settings: settings));
  }

  Future<void> resetAllData() async {
    // 직접 '전부 지우기'를 고른 경우다. 불러오기가 실패해 저장이 막혀 있어도
    // 이건 통과시켜야 사용자가 빠져나올 수 있다.
    await _commit(AppData.empty().copyWith(settings: settings), force: true);
  }

  Future<File> exportBackup() async {
    final now = DateTime.now();
    final next = data.copyWith(lastBackupAt: now);
    await _commit(next);
    return _localRepository.exportBackup(next);
  }

  Future<void> shareBackup() async {
    final file = await exportBackup();
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], text: '애니 체크 백업'),
    );
  }

  Future<AppData?> pickBackup() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    final path = result?.files.single.path;
    if (path == null) return null;
    return _localRepository.parseBackup(await File(path).readAsString());
  }

  Future<void> restoreBackup(AppData backup) async =>
      _commit(backup.copyWith(updatedAt: DateTime.now()), force: true);

  Future<void> _commit(AppData next, {bool force = false}) async {
    final previous = data;
    data = next.copyWith(updatedAt: DateTime.now());
    // 불러오기가 실패한 상태에서 저장하면 깨진 원본 자리에 빈 보관함이
    // 덮여 쓰인다. 백업 복원만 예외로 두고, 그때 정상 상태로 되돌린다.
    if (force) error = null;
    if (error == null) {
      try {
        await _localRepository.save(data);
      } catch (_) {
        // 저장이 안 됐는데 메모리만 새 값으로 두면, 화면에는 바뀐 것처럼
        // 보이고 파일에는 안 들어간 상태가 남는다. 다음 저장이 성공할 때
        // 그 값이 함께 들어가므로 되돌려서 화면과 파일을 맞춘다.
        data = previous;
        notifyListeners();
        rethrow;
      }
    }
    notifyListeners();
  }
}

/// 예외 문자열은 화면에 그대로 띄우지 않는다. 원문은 디버그 로그로만 남긴다.
String _friendlyError(Object error) {
  final text = '$error';
  debugPrint('anime_checker: $text');
  if (text.contains('TimeoutException')) return '응답이 늦어요. 잠시 뒤 다시 시도해 주세요.';
  if (text.contains('SocketException') ||
      text.contains('HandshakeException') ||
      text.contains('ClientException')) {
    return '인터넷 연결을 확인해 주세요.';
  }
  return '잠시 뒤 다시 시도해 주세요.';
}
