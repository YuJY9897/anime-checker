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
    // 걸러진 목록에 한 편만 남았으면 묶어 보여줄 것이 없다. 묶음으로 두면
    // '시리즈 1' 카드가 생기고, 보류가 섞인 묶음은 보관함과 보류에
    // 각각 한 칸씩 쪼개져 두 군데에 나타난다.
    if (members.length < 2) {
      entries.add(SeriesEntry.single(anime));
      continue;
    }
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

/// 작품 묶음의 진행률. 본편 회차를 모두 더해서 센다. 외전도 함께 센다.
/// 상세의 작품별 진행률과 기준이 같다.
///
/// 카드가 세는 편 수와 같은 목록으로 세야 한다. 카드는 걸러진 멤버만 세는데
/// 진행률만 묶음 전체로 세면 '시리즈 2편'에 안 보이는 작품의 회차가 섞인다.
({int watched, int total}) animeProgress(AppData data, List<Anime> items) {
  var watched = 0;
  var total = 0;
  for (final anime in items) {
    watched += watchedCount(data, anime);
    total += totalEpisodeCount(anime);
  }
  return (watched: watched, total: total);
}

/// 그룹 전체의 진행률. 시리즈 상세 머리글처럼 묶음 전체를 보는 곳에서 쓴다.
({int watched, int total}) groupProgress(AppData data, SeriesGroup group) =>
    animeProgress(data, [
      for (final id in group.allIds)
        if (data.animeList[id] != null) data.animeList[id]!,
    ]);

/// 묶음 전체의 방영 상태. 안에 방영 중인 작품이 있으면 '방영중', 없더라도
/// 다음 기수를 기다리는 작품이 있으면 '다음 기수 예정', 전부 끝났으면 '완결'.
///
/// 묶음 카드가 '방영중' 아니면 빈칸만 쓰면, 같은 격자에서 단일 카드는
/// '완결'·'다음 기수 예정'까지 적는데 묶음만 아무 말이 없어 달라 보인다.
String groupStatusLabel(List<Anime> members, {DateTime? now}) {
  final labels = {
    for (final anime in members) animeStatusLabel(anime, now: now),
  };
  for (final rank in ['방영중', '다음 기수 예정', '완결']) {
    if (labels.contains(rank)) return rank;
  }
  return '';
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
///
/// 두 글자짜리 앞부분은 버린다. 'Re:'는 제목 짓는 흔한 틀이라서,
/// Re:제로와 Re:크리에이터즈처럼 아무 상관 없는 작품이 서로 추천됐다.
String _seriesKey(String title) {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return '';
  for (final mark in ['/', ':', '：']) {
    final at = trimmed.indexOf(mark);
    if (at > 0) {
      final key = trimmed.substring(0, at).trim().toLowerCase();
      return key.length >= 3 ? key : '';
    }
  }
  return '';
}
