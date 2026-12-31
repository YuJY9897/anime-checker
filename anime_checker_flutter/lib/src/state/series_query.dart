// 시리즈 묶음에서 값을 읽어 계산하는 순수 함수 모음.
// 목록 화면이 모두 같은 규칙으로 묶어 보여주도록 한 군데에 모은다.
import '../data/models/models.dart';
import 'anime_query.dart';

/// 목록 화면에 놓는 한 칸. 묶이지 않은 작품은 anime만, 묶인 작품은 group만
/// 채워진다. 둘 다 비는 일은 없다.
class SeriesEntry {
  const SeriesEntry.single(Anime this.anime)
    : group = null,
      guessedTitle = null,
      members = const [];
  const SeriesEntry.grouped(SeriesGroup this.group, this.members)
    : anime = null,
      guessedTitle = null;

  /// 검색에서 제목만 보고 같은 시리즈로 짐작한 칸. 저장된 묶음이 아니라서
  /// 보관함에 없는 작품도 들어 있다.
  const SeriesEntry.guessed(String this.guessedTitle, this.members)
    : anime = null,
      group = null;

  final Anime? anime;
  final SeriesGroup? group;

  /// 짐작한 묶음의 이름. 저장된 묶음이면 null.
  final String? guessedTitle;

  /// 그룹일 때 그 안에 실제로 들어 있는 작품들. 본편이 앞, 외전이 뒤.
  final List<Anime> members;

  bool get isGroup => group != null || guessedTitle != null;

  String get id =>
      group?.id ?? (guessedTitle == null ? anime!.id : 'series:$guessedTitle');

  String get title => group?.title ?? guessedTitle ?? anime!.title;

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
/// 저장해 둔 묶음은 그대로 한 칸이 되고, 묶어 두지 않았어도 제목 앞부분이
/// 같으면 한 칸으로 모은다. 그 자리는 묶음에서 처음 만난 작품의 자리다.
/// 정렬이 이미 되어 있으면 순서가 유지된다.
List<SeriesEntry> foldIntoSeries(AppData data, List<Anime> items) =>
    _fold(data, items, keepSavedGroups: true);

/// 검색 결과를 시리즈 단위로 접는다.
///
/// 보관함 묶음은 보관함에 넣은 작품만 담아서, 묶어 둔 시리즈를 다시 검색하면
/// 묶음 칸 옆에 같은 시리즈의 다른 작품이 하나씩 또 나왔다. 검색은 '이 시리즈에
/// 뭐가 있나'를 보는 자리라 저장 묶음도 짐작한 칸과 똑같이 다뤄, 보관함에 없는
/// 작품까지 한 칸에 모은다. 칸을 누르면 안에 든 작품을 각각 추가할 수 있다.
List<SeriesEntry> foldSearchResults(AppData data, List<Anime> items) =>
    _fold(data, items, keepSavedGroups: false);

/// 보관함과 검색이 같은 규칙으로 묶도록 한 군데에 둔다.
///
/// [keepSavedGroups]가 참이면, 저장해 둔 묶음에 든 작품만으로 칸이 채워질 때
/// 저장된 순서(본편 다음 외전)를 지키는 묶음 칸이 되어 누르면 시리즈 화면으로
/// 간다. 짐작으로 합류한 작품이 섞이면 그 작품은 아직 묶음에 저장돼 있지
/// 않으므로, 칸에 적힌 수와 시리즈 화면에 보이는 수가 어긋나지 않도록
/// 짐작 칸으로 둔다.
List<SeriesEntry> _fold(
  AppData data,
  List<Anime> items, {
  required bool keepSavedGroups,
}) {
  final keyOf = <String, String>{};
  final labelOf = <String, String>{};
  for (final anime in items) {
    // 묶음에서 일부러 뺀 작품은 제목이 같은 계열이어도 다시 모으지 않는다.
    if (data.unlinkedAnime[anime.id] == true) continue;
    final prefix = _seriesPrefix(anime.title);
    if (prefix.isEmpty) continue;
    final key = prefix.toLowerCase();
    keyOf[anime.id] = key;
    labelOf.putIfAbsent(key, () => prefix);
  }
  // '페이트 그랜드 카니발'이나 '진격의 거인'처럼 구분자가 없는 제목은, 같은
  // 목록 안에 이미 있는 앞부분과 같거나 그 앞부분 + 공백으로 시작할 때만
  // 넣는다. 아무 제목이나 첫 낱말로 묶으면 '나의 행복한 결혼'과
  // '나의 히어로 아카데미아'가 한 칸이 된다.
  // 겹치는 앞부분이 여럿이면 긴 쪽이 더 좁게 가리키므로 긴 쪽을 쓴다.
  final keys = labelOf.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final anime in items) {
    if (keyOf.containsKey(anime.id)) continue;
    if (data.unlinkedAnime[anime.id] == true) continue;
    final title = _withoutKind(anime.title).toLowerCase();
    for (final key in keys) {
      if (title == key || title.startsWith('$key ')) {
        keyOf[anime.id] = key;
        break;
      }
    }
  }
  // 사용자가 직접 묶은 시리즈는 제목이 달라도 한 칸에 둔다. 제목으로 짐작한
  // 것보다 사람이 묶은 것이 세다. 이게 없으면 'Fate/Grand Order'처럼 앞부분이
  // 다른 멤버가 묶음 칸 옆에 또 나오고, 그 칸에도 같은 묶음 이름이 붙는다.
  final owner = <String, String>{};
  final grouped = <String, String>{};
  for (final anime in items) {
    final group = groupOf(data, anime.id);
    if (group == null) continue;
    grouped[anime.id] = 'group:${group.id}';
    final key = keyOf[anime.id];
    // 한 묶음이 '페이트…'와 'Fate…'처럼 앞부분을 둘 이상 가질 수 있다.
    // 그 앞부분들을 모두 이 묶음이 가져가야 칸이 둘로 갈리지 않는다.
    // 따로 만든 두 묶음이 앞부분이 같으면 먼저 나온 쪽이 갖는다. 나중 묶음은
    // 자기 칸에 그대로 남아, 나눠 놓은 뜻이 사라지지 않는다.
    if (key != null) owner.putIfAbsent(key, () => group.id);
  }
  for (final anime in items) {
    final mine = grouped[anime.id];
    if (mine != null) {
      keyOf[anime.id] = mine;
      continue;
    }
    final key = keyOf[anime.id];
    final holder = key == null ? null : owner[key];
    if (holder != null) keyOf[anime.id] = 'group:$holder';
  }
  final members = <String, List<Anime>>{};
  for (final anime in items) {
    final key = keyOf[anime.id];
    if (key == null) continue;
    members.putIfAbsent(key, () => []).add(anime);
  }
  final byId = {for (final anime in items) anime.id: anime};
  final entries = <SeriesEntry>[];
  final seen = <String>{};
  for (final anime in items) {
    final key = keyOf[anime.id];
    final mates = key == null ? null : members[key];
    if (mates == null || mates.length < 2) {
      entries.add(SeriesEntry.single(anime));
      continue;
    }
    if (!seen.add(key!)) continue;
    final saved = _savedGroupOf(data, mates);
    final loose = saved == null
        ? mates
        : [
            for (final mate in mates)
              if (!saved.contains(mate.id)) mate,
          ];
    if (keepSavedGroups && saved != null && loose.isEmpty) {
      entries.add(
        SeriesEntry.grouped(saved, [
          for (final id in saved.allIds)
            if (byId[id] != null) byId[id]!,
        ]),
      );
      continue;
    }
    // 이미 묶어 둔 시리즈면 사용자가 붙인 이름을 그대로 쓴다.
    final prefix = labelOf[key];
    final label =
        saved?.title ?? (prefix == null ? mates.first.title : '$prefix 시리즈');
    entries.add(SeriesEntry.guessed(label, mates));
  }
  return entries;
}

/// 칸에 든 작품 가운데 저장된 묶음에 들어 있는 첫 작품의 묶음.
SeriesGroup? _savedGroupOf(AppData data, List<Anime> mates) {
  for (final mate in mates) {
    final saved = groupOf(data, mate.id);
    if (saved != null) return saved;
  }
  return null;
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
String _seriesKey(String title) => _seriesPrefix(title).toLowerCase();

/// TMDB 한국어 제목은 극장판에 '극장판 '을 붙인다. 그대로 두면 '/' 앞이
/// '극장판 Fate'가 되어 같은 작품의 TV판 'Fate/…'와 다른 칸으로 떨어진다.
/// 작품 이름이 아니라 종류를 가리키는 말이라 묶을 때는 떼고 본다.
String _withoutKind(String title) =>
    title.trim().replaceFirst(RegExp(r'^극장판\s+'), '');

/// 제목에 적힌 그대로의 앞부분. 묶음 이름에 쓰려고 대소문자를 남긴다.
String _seriesPrefix(String title) {
  final trimmed = _withoutKind(title);
  if (trimmed.isEmpty) return '';
  // 목록 순서대로 찾으면 ':'이 '/'보다 앞에 있는 제목에서 부제까지 앞부분에
  // 들어간다. 제목에서 가장 앞에 오는 구분자를 쓴다.
  var at = -1;
  for (final mark in ['/', '／', ':', '：']) {
    final found = trimmed.indexOf(mark);
    if (found > 0 && (at < 0 || found < at)) at = found;
  }
  if (at < 0) return '';
  final prefix = trimmed.substring(0, at).trim();
  return prefix.length >= 3 ? prefix : '';
}
