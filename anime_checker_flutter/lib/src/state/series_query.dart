// 시리즈 묶음에서 값을 읽어 계산하는 순수 함수 모음.
// 목록 화면이 모두 같은 규칙으로 묶어 보여주도록 한 군데에 모은다.
import '../data/models/models.dart';
import 'anime_query.dart';

/// 목록 화면에 놓는 한 칸. 묶이지 않은 작품은 anime만, 묶인 작품은 group만
/// 채워진다. 둘 다 비는 일은 없다.
class SeriesEntry {
  const SeriesEntry.single(Anime this.anime) : group = null, members = const [];
  const SeriesEntry.grouped(SeriesGroup this.group, this.members)
    : anime = null;

  final Anime? anime;
  final SeriesGroup? group;

  /// 그룹일 때 그 안에 실제로 들어 있는 작품들. 본편이 앞, 외전이 뒤.
  final List<Anime> members;

  bool get isGroup => group != null;

  String get id => group?.id ?? anime!.id;

  String get title => group?.title ?? anime!.title;

  /// 그룹 표지를 따로 정하지 않았으면 안에서 표지가 있는 첫 작품을 쓴다.
  String get posterUrl {
    final chosen = group?.posterUrl ?? '';
    if (chosen.trim().isNotEmpty) return chosen;
    if (anime != null) return anime!.posterUrl;
    for (final member in members) {
      if (member.posterUrl.trim().isNotEmpty) return member.posterUrl;
    }
    return '';
  }

  /// 묶음 안의 작품들. 묶이지 않았으면 자기 자신 하나.
  List<Anime> get animeList => isGroup ? members : [anime!];
}

/// 작품이 속한 그룹. 없으면 null.
SeriesGroup? groupOf(AppData data, String animeId) {
  for (final group in data.seriesGroups.values) {
    if (group.contains(animeId)) return group;
  }
  return null;
}

/// 작품 목록을 묶음 단위로 접는다.
///
/// 같은 그룹에 속한 작품이 여러 개 있어도 칸은 하나만 나온다. 그 자리는
/// 그룹에서 처음 만난 작품의 자리다. 정렬이 이미 되어 있으면 순서가 유지된다.
List<SeriesEntry> foldIntoSeries(AppData data, List<Anime> items) {
  final entries = <SeriesEntry>[];
  final seenGroups = <String>{};
  final byId = {for (final anime in items) anime.id: anime};
  for (final anime in items) {
    final group = groupOf(data, anime.id);
    if (group == null) {
      entries.add(SeriesEntry.single(anime));
      continue;
    }
    if (!seenGroups.add(group.id)) continue;
    // 그룹에 적힌 순서(본편 다음 외전)대로, 이 목록에 있는 것만 모은다.
    final members = [
      for (final id in group.allIds)
        if (byId[id] != null) byId[id]!,
    ];
    entries.add(SeriesEntry.grouped(group, members));
  }
  return entries;
}

/// 그룹 안에서 본편으로 분류된 작품들. 저장된 순서를 지킨다.
List<Anime> groupMainAnime(AppData data, SeriesGroup group) => [
  for (final id in group.mainIds)
    if (data.animeList[id] != null) data.animeList[id]!,
];

/// 그룹 안에서 외전으로 분류된 작품들.
List<Anime> groupSideAnime(AppData data, SeriesGroup group) => [
  for (final id in group.sideIds)
    if (data.animeList[id] != null) data.animeList[id]!,
];

/// 그룹 전체의 진행률. 안에 든 작품들의 본편 회차를 모두 더해서 센다.
/// 외전도 그룹에 들어 있으면 함께 센다. 상세의 작품별 진행률과 기준이 같다.
({int watched, int total}) groupProgress(AppData data, SeriesGroup group) {
  var watched = 0;
  var total = 0;
  for (final id in group.allIds) {
    final anime = data.animeList[id];
    if (anime == null) continue;
    watched += watchedCount(data, anime);
    total += totalEpisodeCount(anime);
  }
  return (watched: watched, total: total);
}

/// 제목이 비슷해서 같은 시리즈일 만한 작품들.
///
/// TMDB에는 시리즈를 잇는 정보가 없어서 제목으로 짐작하는 수밖에 없다.
/// 진격! 거인중학교처럼 제목이 달라지면 못 찾으므로, 이것은 추천일 뿐이고
/// 최종 판단은 사람이 한다.
List<Anime> suggestSeriesMates(AppData data, Anime anime) {
  final key = _seriesKey(anime.title);
  if (key.isEmpty) return const [];
  return allAnime(data)
      .where(
        (other) =>
            other.id != anime.id &&
            groupOf(data, other.id) == null &&
            _seriesKey(other.title) == key,
      )
      .toList();
}

/// 제목에서 시리즈를 가르는 앞부분을 뽑는다.
/// '페이트/제로' -> '페이트', '페이트/스테이 나이트 [무한의 검제]' -> '페이트'.
String _seriesKey(String title) {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return '';
  for (final mark in ['/', ':', '：']) {
    final at = trimmed.indexOf(mark);
    if (at > 0) return trimmed.substring(0, at).trim().toLowerCase();
  }
  return '';
}
