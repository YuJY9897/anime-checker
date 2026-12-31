// 저장된 데이터에서 값을 읽어 계산하는 순수 함수 모음.
// 상태를 바꾸지 않으므로 컨트롤러 없이도 그대로 테스트할 수 있다.
import '../core/format/date_text.dart';
import '../data/models/models.dart';

List<Anime> allAnime(AppData data) =>
    data.animeList.values.toList()..sort((a, b) => a.title.compareTo(b.title));

bool isDropped(AppData data, String animeId) =>
    data.dropped[animeId] == true || data.animeList[animeId]?.dropped == true;

List<Anime> libraryAnime(AppData data) =>
    allAnime(data).where((anime) => !isDropped(data, anime.id)).toList();

List<Anime> droppedAnime(AppData data) =>
    allAnime(data).where((anime) => isDropped(data, anime.id)).toList();

List<WishItem> wishItems(AppData data) =>
    data.wishList.values.toList()..sort((a, b) => a.title.compareTo(b.title));

bool isWished(AppData data, String animeId) =>
    data.wishList.containsKey(animeId);

bool isInLibrary(AppData data, String animeId) =>
    data.animeList.containsKey(animeId);

String episodeKey(String animeId, int seasonNumber, int episodeNumber) =>
    '$animeId:s$seasonNumber:e$episodeNumber';

bool isEpisodeWatched(
  AppData data,
  String animeId,
  int seasonNumber,
  int episodeNumber,
) {
  return data.watchedEpisodes[episodeKey(
        animeId,
        seasonNumber,
        episodeNumber,
      )] ==
      true;
}

bool isMovieWatched(AppData data, String movieId) =>
    data.watchedMovies[movieId] == true;

/// 시즌 0은 OVA·특별편(외전)이라 본편 진행률과 "이어볼 화"에서 뺀다.
/// 섞으면 다 본 작품이 미완으로 바뀌고 보관함 정렬과 통계가 흔들린다.
List<AnimeSeason> mainSeasons(Anime anime) =>
    anime.seasons.where((season) => season.number != 0).toList();

int watchedCount(AppData data, Anime anime) {
  var count = 0;
  for (final season in mainSeasons(anime)) {
    for (final episode in season.episodes) {
      if (isEpisodeWatched(data, anime.id, season.number, episode.number)) {
        count++;
      }
    }
  }
  return count;
}

int watchedCountForSeason(AppData data, Anime anime, AnimeSeason season) {
  var count = 0;
  for (final episode in season.episodes) {
    if (isEpisodeWatched(data, anime.id, season.number, episode.number)) {
      count++;
    }
  }
  return count;
}

int totalEpisodeCount(Anime anime) =>
    mainSeasons(anime).fold(0, (sum, season) => sum + season.episodes.length);

/// 극장판 시청 기록의 키.
///
/// 보관함에 한 작품으로 들어온 극장판은 id 앞에 'movie-'가 붙지만, TV 상세의
/// 극장판 칸은 TMDB id를 그대로 쓴다. 키를 맞추지 않으면 같은 극장판을 한쪽에서
/// 체크해도 다른 쪽에는 안 보인다.
String movieWatchKey(String id) =>
    id.startsWith('movie-') ? id.substring('movie-'.length) : id;

String progressLabel(AppData data, Anime anime) {
  // 극장판은 회차가 없다. 회차로 세면 늘 '0화'라 '정보 확인 중'만 뜬다.
  if (anime.isMovie) {
    return isMovieWatched(data, movieWatchKey(anime.id)) ? '봤어요' : '아직 안 봤어요';
  }
  final total = totalEpisodeCount(anime);
  final watched = watchedCount(data, anime);
  if (total == 0) return '정보 확인 중';
  if (watched >= total) return '$watched/$total화 완료';
  final percent = ((watched / total) * 100).round();
  return '$watched/$total화 · $percent%';
}

String latestWatchLabel(AppData data, Anime anime) {
  var latestSeason = 0;
  var latestEpisode = 0;
  // 외전은 빼고, 순서대로 훑은 마지막이 아니라 실제로 가장 뒤 좌표를 고른다.
  // 시즌 목록이 번호순이 아닐 수 있어 순서만 믿으면 엉뚱한 화가 나온다.
  for (final season in mainSeasons(anime)) {
    for (final episode in season.episodes) {
      if (!isEpisodeWatched(data, anime.id, season.number, episode.number)) {
        continue;
      }
      if (season.number > latestSeason ||
          (season.number == latestSeason && episode.number > latestEpisode)) {
        latestSeason = season.number;
        latestEpisode = episode.number;
      }
    }
  }
  if (latestEpisode == 0) return '아직 시청 기록 없음';
  return '최근 시즌 $latestSeason · $latestEpisode화';
}

double progressRatio(AppData data, Anime anime) {
  final total = totalEpisodeCount(anime);
  if (total == 0) return 0;
  return watchedCount(data, anime) / total;
}

String animeNote(AppData data, String animeId) =>
    data.animeNotes[animeId]?.trim() ?? '';

String droppedReason(AppData data, String animeId) =>
    data.droppedReasons[animeId]?.trim() ?? '';

/// 보관함에서 오늘 이어볼 화를 작품마다 하나씩 골라 방영일 순으로 정렬한다.
List<EpisodeTarget> todayTargets(AppData data) {
  final today = DateTime.now();
  final todayOnly = DateTime(today.year, today.month, today.day);
  final targets = <EpisodeTarget>[];
  for (final anime in libraryAnime(data)) {
    EpisodeTarget? nextTarget;
    for (final season in mainSeasons(anime)) {
      for (final episode in season.episodes) {
        final date = parseDate(episode.airDate);
        if (date != null) {
          final airDay = DateTime(date.year, date.month, date.day);
          if (airDay.isAfter(todayOnly)) continue;
        }
        if (!isEpisodeWatched(data, anime.id, season.number, episode.number)) {
          nextTarget = EpisodeTarget(
            anime: anime,
            season: season,
            episode: episode,
          );
          break;
        }
      }
      if (nextTarget != null) break;
    }
    if (nextTarget != null) targets.add(nextTarget);
  }
  targets.sort(_compareEpisodeTargets);
  return targets;
}

int _compareEpisodeTargets(EpisodeTarget a, EpisodeTarget b) {
  final aDate = parseDate(a.episode.airDate);
  final bDate = parseDate(b.episode.airDate);
  if (aDate != null && bDate != null) {
    // 최근에 새 화가 나온 작품이 위로. 예전에는 오래된 순이라 몇 년 전
    // 작품이 맨 위에 있고 어제 올라온 화가 아래로 밀렸다.
    final compared = bDate.compareTo(aDate);
    if (compared != 0) return compared;
  } else if (aDate != null) {
    return -1;
  } else if (bDate != null) {
    return 1;
  }
  return a.anime.title.compareTo(b.anime.title);
}

/// 방영일을 아는 화가 하나라도 있는지.
bool hasEpisodeAirDates(Anime anime) {
  for (final season in mainSeasons(anime)) {
    for (final episode in season.episodes) {
      if (parseDate(episode.airDate) != null) return true;
    }
  }
  return false;
}

/// 지금 방영 중으로 보는 범위. 오늘을 가운데 둔 앞뒤 14일.
/// airsAroundNow와 inferredCurrentWeekday가 같은 창을 써야, 편성표에 들어간
/// 작품의 요일이 그 창 밖 회차에서 나오는 일이 없다.
({DateTime from, DateTime to}) airingWindow({DateTime? now}) {
  final base = now ?? DateTime.now();
  final today = DateTime(base.year, base.month, base.day);
  return (
    from: today.subtract(const Duration(days: 14)),
    to: today.add(const Duration(days: 14)),
  );
}

/// 지금 방영 중인지. 오늘을 가운데 둔 앞뒤 14일 안에 나온(나올) 화가 있어야
/// 한다.
///
/// 예전에는 아래쪽 경계만 봤다. 그래서 몇 달 뒤 예정 화가 하나라도 있으면
/// 방영이 끝난 작품도 계속 '방영중'이 됐다. 마슐은 마지막 화가 2027-01-10
/// 예정인데 그것 때문에 편성표에 남아 있었다.
bool airsAroundNow(Anime anime, {DateTime? now}) {
  final window = airingWindow(now: now);
  final from = window.from;
  final to = window.to;
  for (final season in mainSeasons(anime)) {
    for (final episode in season.episodes) {
      final date = parseDate(episode.airDate);
      if (date == null) continue;
      final day = DateTime(date.year, date.month, date.day);
      if (!day.isBefore(from) && !day.isAfter(to)) return true;
    }
  }
  return false;
}

/// 작품의 방영 상태. 셋을 가른다.
///
/// TMDB는 다음 기수가 예정된 작품도 완결작도 아닌 'Returning Series'로 둔다.
/// 상태만 믿으면 몇 달 전에 기수가 끝난 작품이 계속 '방영중'으로 보인다.
/// (주술회전 3기는 2026-03-27에 끝났는데 상태는 아직 Returning Series다.)
/// 최근에 나온 화가 있는지 함께 봐서 '방영중'과 '다음 기수 예정'을 나눈다.
/// 'Ended'·'Canceled'는 그대로 '완결'이다. 완전히 끝난 것과 다음 기수를
/// 기다리는 것은 다르다.
String animeStatusLabel(Anime anime, {DateTime? now}) {
  final base = animeAiringStatusLabel(
    anime.firstAirDate,
    status: anime.status,
    now: now,
  );
  if (base != '방영중') return base;
  if (hasEpisodeAirDates(anime) && !airsAroundNow(anime, now: now)) {
    return '다음 기수 예정';
  }
  return base;
}

/// 이번 주에 실제로 새 화가 나오는 작품인지. 편성표에 넣는 기준과
/// 보관함·상세의 요일 표시가 같은 함수를 써야, 보관함엔 '방영중 · 금요일'인데
/// 편성표엔 없는 모순이 생기지 않는다.
bool isOnAirThisWeek(Anime anime, {DateTime? now}) {
  if (!isAnimeCurrentlyAiring(
    anime.firstAirDate,
    status: anime.status,
    now: now,
  )) {
    return false;
  }
  if (hasEpisodeAirDates(anime) && !airsAroundNow(anime, now: now)) {
    return false;
  }
  return true;
}

Map<String, List<Anime>> scheduleByWeekday(AppData data, {DateTime? now}) {
  final map = <String, List<Anime>>{};
  // 보류한 작품은 넣지 않는다. 안 보기로 하고 뺀 것이 편성표에 남아 있으면
  // 보류가 보류가 아니다. 예전에는 '보류' 라벨을 붙여 함께 보여줬다.
  for (final anime in libraryAnime(data)) {
    // TMDB는 완결작도 'Returning Series'로 두는 일이 많다. 상태만 믿으면
    // 다 끝난 작품이 편성표에 영영 남으므로, 회차 정보가 있으면
    // 지금 방영 중인 화가 있는지 함께 본다.
    if (!isOnAirThisWeek(anime, now: now)) continue;
    final storedWeekday = normalizedWeekday(anime.weekday);
    final weekday = storedWeekday.isNotEmpty
        ? storedWeekday
        : inferredCurrentWeekday(anime, now: now);
    if (weekday.isEmpty) continue;
    map.putIfAbsent(weekday, () => []).add(anime);
  }
  for (final items in map.values) {
    items.sort((a, b) => a.title.compareTo(b.title));
  }
  return map;
}

String normalizedWeekday(String value) {
  const weekdays = ['월요일', '화요일', '수요일', '목요일', '금요일', '토요일', '일요일'];
  final text = value.trim();
  for (final weekday in weekdays) {
    if (text.contains(weekday)) return weekday;
  }
  return '';
}

/// 편성 요일이 저장돼 있지 않으면 최근 방영일에서 요일을 추정한다.
///
/// 방영 중인지 판정할 때와 같은 창(앞뒤 14일)을 쓴다. 아래쪽만 막으면
/// '지금 방영중'은 앞뒤 14일로 받으면서 요일은 몇 달 뒤 예정 화에서 가져와,
/// 작품이 엉뚱한 요일 칸에 올라간다.
String inferredCurrentWeekday(Anime anime, {DateTime? now}) {
  final window = airingWindow(now: now);
  DateTime? bestDate;
  for (final season in mainSeasons(anime)) {
    for (final episode in season.episodes) {
      final date = parseDate(episode.airDate);
      // 연도까지 보면 1월 초에 작년 12월 방영분이 전부 걸러져 편성표가 빈다.
      if (date == null) continue;
      final day = DateTime(date.year, date.month, date.day);
      if (day.isBefore(window.from) || day.isAfter(window.to)) continue;
      // '최근' 방영일이어야 한다. 예전에는 가장 이른 날을 골라
      // 2주 창 맨 앞 회차의 요일이 나왔다.
      if (bestDate == null || day.isAfter(bestDate)) bestDate = day;
    }
  }
  if (bestDate == null) return '';
  return weekdayLabel(bestDate);
}

/// 띄어쓰기를 무시하고 견줄 수 있게 공백을 지우고 소문자로 맞춘다.
String packedTitle(String text) =>
    text.replaceAll(RegExp(r'\s+'), '').toLowerCase();

List<Anime> searchLocal(AppData data, String keyword) {
  final lowered = keyword.toLowerCase();
  // 띄어쓰기를 지우고 견준다. '장송의프리렌'이나 '주술 회전'처럼 띄어쓰기가
  // 제목과 달라도 걸린다.
  final packed = packedTitle(keyword);
  if (packed.isEmpty) return const [];
  return allAnime(data).where((anime) {
    // 작품 번호는 정확히 같을 때만 친다. 부분 일치로 두면 '1'만 쳐도
    // 번호에 1이 든 작품이 줄줄이 걸려 제목 검색 결과를 밀어냈다.
    return anime.id.toLowerCase() == lowered ||
        packedTitle(anime.title).contains(packed) ||
        packedTitle(anime.originalTitle).contains(packed);
  }).toList();
}

/// 저장된 작품을 앞세우고, 검색 결과에만 있는 작품을 뒤에 붙인다.
List<Anime> mergeAnimeResults(List<Anime> local, List<Anime> remote) {
  final merged = <String, Anime>{};
  for (final item in local) {
    merged[item.id] = item;
  }
  for (final item in remote) {
    merged.putIfAbsent(item.id, () => item);
  }
  return merged.values.toList();
}

BackupSummary summarize(AppData target) {
  return BackupSummary(
    total: target.animeList.length,
    dropped: target.dropped.values.where((value) => value).length,
    wish: target.wishList.length,
    watched:
        target.watchedEpisodes.values.where((value) => value).length +
        target.watchedMovies.values.where((value) => value).length,
  );
}

DataDiagnostics diagnostics(AppData data) {
  final items = data.animeList.values;
  return DataDiagnostics(
    total: items.length,
    noPoster: items.where((anime) => anime.posterUrl.trim().isEmpty).length,
    noSeason: items.where((anime) => anime.seasons.isEmpty).length,
    noGenre: items.where((anime) => anime.genres.isEmpty).length,
    dropped: droppedAnime(data).length,
    notes: data.animeNotes.length,
  );
}
