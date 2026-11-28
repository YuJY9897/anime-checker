import 'package:anime_checker_flutter/src/data/models/models.dart';
import 'package:anime_checker_flutter/src/state/anime_mutation.dart';
import 'package:anime_checker_flutter/src/state/series_query.dart';
import 'package:flutter_test/flutter_test.dart';

Anime makeAnime(String id, String title, {int episodes = 2}) => Anime(
  id: id,
  title: title,
  originalTitle: '',
  posterUrl: 'poster-$id',
  genres: const ['액션'],
  status: 'Ended',
  weekday: '',
  firstAirDate: '2013-04-07',
  seasons: [
    AnimeSeason(
      number: 1,
      name: '시즌 1',
      subtitle: '',
      posterUrl: '',
      episodes: [
        for (var i = 1; i <= episodes; i += 1)
          Episode(number: i, title: '$i화', airDate: '2013-04-0$i'),
      ],
    ),
  ],
  movies: const [],
  dropped: false,
);

void main() {
  // 진격의 거인(1429)과 진격! 거인중학교(63510)는 TMDB에서 서로 다른 작품이고
  // 제목도 달라 자동으로는 묶이지 않는다. 사람이 묶은 결과를 다룬다.
  final aot = makeAnime('1429', '진격의 거인', episodes: 4);
  final juniorHigh = makeAnime('63510', '진격! 거인중학교', episodes: 2);
  final other = makeAnime('95479', '주술회전');

  AppData dataWith({
    SeriesGroup? group,
    Map<String, bool> watched = const {},
  }) => AppData.empty().copyWith(
    animeList: {'1429': aot, '63510': juniorHigh, '95479': other},
    watchedEpisodes: watched,
    seriesGroups: group == null ? const {} : {group.id: group},
  );

  final aotGroup = const SeriesGroup(
    id: 'g1',
    title: '진격의 거인 시리즈',
    mainIds: ['1429'],
    sideIds: ['63510'],
  );

  test('묶이지 않은 작품은 그대로 한 칸씩 나온다', () {
    final data = dataWith();
    final entries = foldIntoSeries(data, [aot, juniorHigh, other]);

    expect(entries.length, 3);
    expect(entries.every((entry) => !entry.isGroup), isTrue);
  });

  test('묶인 작품들은 한 칸으로 접힌다', () {
    final data = dataWith(group: aotGroup);
    final entries = foldIntoSeries(data, [aot, juniorHigh, other]);

    expect(entries.length, 2);
    expect(entries.first.isGroup, isTrue);
    expect(entries.first.title, '진격의 거인 시리즈');
    expect(entries.first.members.map((a) => a.id), ['1429', '63510']);
    expect(entries.last.isGroup, isFalse);
    expect(entries.last.title, '주술회전');
  });

  test('그룹 칸은 본편 첫 작품의 표지를 쓴다', () {
    final data = dataWith(group: aotGroup);
    final entry = foldIntoSeries(data, [aot, juniorHigh]).first;

    expect(entry.posterUrl, 'poster-1429');
  });

  test('본편과 외전이 나뉘어 나온다', () {
    final data = dataWith(group: aotGroup);

    expect(groupMainAnime(data, aotGroup).map((a) => a.id), ['1429']);
    expect(groupSideAnime(data, aotGroup).map((a) => a.id), ['63510']);
  });

  // 묶어도 시청 기록 좌표({작품id}:s{시즌}:e{화})는 바뀌지 않는다.
  // 그래서 묶기 전에 센 기록이 묶은 뒤에도 그대로 읽힌다.
  test('그룹 진행률은 안에 든 작품들의 기록을 합친다', () {
    final data = dataWith(
      group: aotGroup,
      watched: {'1429:s1:e1': true, '1429:s1:e2': true, '63510:s1:e1': true},
    );

    final progress = groupProgress(data, aotGroup);

    expect(progress.watched, 3);
    expect(progress.total, 6); // 본편 4화 + 외전 2화
  });

  // 두 작품을 한 번에 넣어야 한다. 하나씩 넣으면 멤버가 한 개뿐인 중간
  // 상태가 생기는데, 그 상태는 묶음이 아니라서 저장할 때 지워진다. 그래서
  // 두 번째 작품이 이어받을 그룹이 사라지고 아무것도 묶이지 않았다.
  test('한 번에 둘을 넣어야 묶음이 남는다', () {
    const empty = SeriesGroup(id: 'g1', title: '진격의 거인 시리즈');

    final onlyAnchor = empty.with_('1429', asSide: false);
    expect(onlyAnchor.allIds.length, 1, reason: '한 개짜리는 묶음이 아니다');

    final both = onlyAnchor.with_('63510', asSide: true);
    expect(both.mainIds, ['1429']);
    expect(both.sideIds, ['63510']);
    expect(both.allIds.length, 2);
  });

  test('본편과 외전 사이를 옮겨도 중복되지 않는다', () {
    final moved = aotGroup.with_('63510', asSide: false);

    expect(moved.mainIds, ['1429', '63510']);
    expect(moved.sideIds, isEmpty);
  });

  test('그룹에서 빼면 다시 따로 나온다', () {
    final data = dataWith(group: aotGroup.without('63510'));
    final entries = foldIntoSeries(data, [aot, juniorHigh, other]);

    expect(entries.length, 3);
  });

  // 작품을 지웠는데 그룹에 id가 남으면 '본편 2편'이라고 적혀 있는데 하나만
  // 보이는 상태가 된다. 멤버가 하나만 남은 묶음은 묶음이 아니다.
  test('작품을 지우면 묶음에서도 빠지고, 하나만 남으면 묶음이 사라진다', () {
    final data = dataWith(group: aotGroup);
    final next = withAnimeRemoved(data, '63510');

    expect(next.animeList.containsKey('63510'), isFalse);
    expect(next.seriesGroups, isEmpty, reason: '하나만 남은 묶음은 사라진다');
  });

  test('셋 중 하나를 지워도 나머지 묶음은 남는다', () {
    final three = const SeriesGroup(
      id: 'g2',
      title: '페이트 시리즈',
      mainIds: ['45845', '37858', '61415'],
    );
    final data = AppData.empty().copyWith(
      animeList: {
        '45845': makeAnime('45845', '페이트/제로'),
        '37858': makeAnime('37858', '페이트/스테이 나이트'),
        '61415': makeAnime('61415', '페이트/무한의 검제'),
      },
      seriesGroups: {'g2': three},
    );

    final next = withAnimeRemoved(data, '37858');

    expect(next.seriesGroups['g2']?.mainIds, ['45845', '61415']);
  });

  // 페이트는 제목 앞부분이 같아 추천이 되지만, 진격! 거인중학교는 제목이
  // 달라 추천되지 않는다. 그래서 추천만으로는 부족하고 사람이 지정해야 한다.
  test('제목 앞부분이 같은 작품만 추천된다', () {
    final zero = makeAnime('45845', '페이트/제로');
    final ubw = makeAnime('61415', '페이트/스테이 나이트 [무한의 검제]');
    final data = AppData.empty().copyWith(
      animeList: {
        '45845': zero,
        '61415': ubw,
        '1429': aot,
        '63510': juniorHigh,
      },
    );

    expect(suggestSeriesMates(data, zero).map((a) => a.id), ['61415']);
    expect(suggestSeriesMates(data, aot), isEmpty);
  });

  // 보류한 작품은 보관함 목록에서 걸러져 나간다. 그러면 묶음 멤버가 하나만
  // 남는데, 그대로 묶음으로 두면 '시리즈 1' 카드가 되고 같은 묶음이
  // 보관함과 보류 양쪽에 한 칸씩 생긴다.
  test('걸러진 목록에 한 편만 남으면 묶지 않는다', () {
    final data = dataWith(group: aotGroup);

    final library = foldIntoSeries(data, [aot, other]);
    expect(library.map((e) => e.isGroup), [false, false]);
    expect(library.first.title, '진격의 거인');

    final dropped = foldIntoSeries(data, [juniorHigh]);
    expect(dropped.single.isGroup, isFalse);
    expect(dropped.single.title, '진격! 거인중학교');

    // 둘 다 있으면 그대로 한 칸으로 접는다.
    final both = foldIntoSeries(data, [aot, juniorHigh, other]);
    expect(both.length, 2);
    expect(both.first.isGroup, isTrue);
  });

  // 묶음 카드가 '방영중'만 적고 나머지는 빈칸이면, 같은 격자의 단일 카드가
  // '완결'·'다음 기수 예정'까지 적는 것과 어긋나 보인다.
  test('묶음 상태는 안에서 가장 센 것을 쓴다', () {
    final ended = makeAnime('2', '끝난 편');
    // Ended는 그대로 완결이다.
    expect(groupStatusLabel([ended, ended]), '완결');

    // Returning Series인데 최근 회차가 있으면 방영중이다.
    final now = DateTime(2026, 11, 28);
    final live = Anime(
      id: '3',
      title: '방영중인 편',
      originalTitle: '',
      posterUrl: '',
      genres: const [],
      status: 'Returning Series',
      weekday: '',
      firstAirDate: '2026-10-03',
      seasons: [
        AnimeSeason(
          number: 1,
          name: '시즌 1',
          subtitle: '',
          posterUrl: '',
          episodes: [Episode(number: 1, title: '1화', airDate: '2026-11-27')],
        ),
      ],
      movies: const [],
      dropped: false,
    );
    expect(groupStatusLabel([ended, live], now: now), '방영중');
  });

  // 손으로 고친 백업처럼 맵 키와 그룹 id가 어긋나면, 화면이 id로 찾을 때
  // 그룹을 못 찾아 시리즈 상세가 '묶음을 찾을 수 없어요'가 된다.
  test('저장본의 맵 키와 그룹 id가 어긋나면 키에 맞춘다', () {
    final json = AppData.empty()
        .copyWith(seriesGroups: {'g1': aotGroup})
        .toJson();
    final groups = json['seriesGroups'] as Map;
    (groups['g1'] as Map)['id'] = '엉뚱한값';

    final restored = AppData.fromJson(Map<String, dynamic>.from(json));

    expect(restored.seriesGroups['g1']?.id, 'g1');
    expect(restored.seriesGroups['g1']?.mainIds, ['1429']);
  });

  // 묶음 카드에 적는 진행률은 그 카드가 세는 멤버만 세야 한다. 묶음 전체로
  // 세면 보류로 빠진 작품의 회차가 섞여 '시리즈 2편'과 숫자가 어긋난다.
  test('멤버 목록만으로 진행률을 센다', () {
    final data = dataWith(
      group: aotGroup,
      watched: {'1429:s1:e1': true, '1429:s1:e2': true, '63510:s1:e1': true},
    );

    // 묶음 전체: 본편 4화 + 외전 2화 중 3화 봤다.
    expect(groupProgress(data, aotGroup), (watched: 3, total: 6));
    // 외전이 걸러진 카드: 본편 4화 중 2화.
    expect(animeProgress(data, [aot]), (watched: 2, total: 4));
  });

  // 'Re:'처럼 두 글자 앞부분은 제목 짓는 흔한 틀이라, 상관없는 작품끼리
  // 서로 추천됐다.
  test('두 글자 앞부분으로는 추천하지 않는다', () {
    final rezero = makeAnime('31246', 'Re:제로부터 시작하는 이세계 생활');
    final recreators = makeAnime('70881', 'Re:크리에이터즈');
    final data = AppData.empty().copyWith(
      animeList: {'31246': rezero, '70881': recreators},
    );

    expect(suggestSeriesMates(data, rezero), isEmpty);
  });
}
