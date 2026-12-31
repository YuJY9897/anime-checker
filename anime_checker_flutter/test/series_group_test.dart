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
  group('극장판 접두어', () {
    // TMDB 한국어 제목은 극장판에 '극장판 '을 붙인다. 그대로 두면 '/' 앞이
    // '극장판 Fate'가 되어 같은 작품의 TV판 'Fate/…'와 다른 칸으로 떨어졌다.
    final tv = makeAnime('63576', 'Fate/kaleid liner 프리즈마☆이리야');
    final movie = makeAnime(
      'movie-461083',
      '극장판 Fate/kaleid liner 프리즈마☆이리야: 설하의 맹세',
    );

    test('극장판이 같은 시리즈 칸에 들어간다', () {
      final entries = foldIntoSeries(AppData.empty(), [tv, movie]);
      expect(entries.length, 1, reason: '두 칸으로 갈리면 안 된다');
      expect(entries.first.members.map((a) => a.id), ['63576', 'movie-461083']);
    });

    test('묶음 이름에 극장판이 남지 않는다', () {
      final entries = foldIntoSeries(AppData.empty(), [tv, movie]);
      expect(entries.first.title, 'Fate 시리즈');
    });
  });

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

  // 검색은 보관함에 없는 작품도 같이 나오는 자리라, 묶음에 든 두 편만 접으면
  // 같은 시리즈가 묶음 칸 옆에 또 나온다.
  group('검색 결과 접기', () {
    final ubw = makeAnime('61415', '페이트/스테이 나이트 [무한의 검제]');
    final zero = makeAnime('45845', '페이트 / 제로');
    final apocrypha = makeAnime('72304', '페이트/아포크리파');
    final carnival = makeAnime('132848', '페이트 그랜드 카니발');
    final jujutsu = makeAnime('95479', '주술회전');

    test('보관함에 없는 같은 시리즈까지 한 칸으로 모은다', () {
      final entries = foldSearchResults(AppData.empty(), [
        ubw,
        apocrypha,
        zero,
        jujutsu,
      ]);

      expect(entries.length, 2);
      expect(entries.first.isGroup, isTrue);
      expect(entries.first.title, '페이트 시리즈');
      expect(entries.first.members.map((anime) => anime.id), [
        '61415',
        '72304',
        '45845',
      ]);
      expect(entries.last.isGroup, isFalse);
    });

    test('묶어 둔 시리즈는 사용자가 붙인 이름을 쓴다', () {
      final data = AppData.empty().copyWith(
        animeList: {'61415': ubw, '45845': zero},
        seriesGroups: {
          'g1': const SeriesGroup(
            id: 'g1',
            title: '페이트',
            posterUrl: '',
            mainIds: ['61415', '45845'],
            sideIds: [],
          ),
        },
      );

      expect(
        foldSearchResults(data, [ubw, zero, apocrypha]).first.title,
        '페이트',
      );
    });

    test('구분자가 없는 제목도 앞부분이 같으면 들어간다', () {
      final entries = foldSearchResults(AppData.empty(), [ubw, carnival]);

      expect(entries.length, 1);
      expect(entries.first.members.length, 2);
    });

    test('앞부분이 같은 작품이 하나뿐이면 묶지 않는다', () {
      final entries = foldSearchResults(AppData.empty(), [ubw, jujutsu]);

      expect(entries.every((entry) => !entry.isGroup), isTrue);
    });

    // 사람이 직접 묶은 것은 제목으로 짐작한 것보다 세다.
    test('앞부분이 달라도 묶어 둔 시리즈면 한 칸에 들어간다', () {
      final grandOrder = makeAnime('90677', 'Fate/Grand Order -절대마수전선-');
      final data = AppData.empty().copyWith(
        seriesGroups: {
          'g1': const SeriesGroup(
            id: 'g1',
            title: '페이트',
            posterUrl: '',
            mainIds: ['45845', '90677'],
            sideIds: [],
          ),
        },
      );

      // 묶음이 '페이트…'와 'Fate…' 두 앞부분을 가지면 둘 다 이 칸으로 와야
      // 한다. 하나만 가져가면 같은 이름의 칸이 둘로 갈린다.
      final kaleid = makeAnime('71244', 'Fate/kaleid liner 프리즈마☆이리야');
      final entries = foldSearchResults(data, [
        grandOrder,
        zero,
        apocrypha,
        kaleid,
      ]);

      expect(entries.length, 1);
      expect(entries.first.title, '페이트');
      expect(entries.first.members.map((anime) => anime.id), [
        '90677',
        '45845',
        '72304',
        '71244',
      ]);
    });

    test('따로 만든 두 묶음은 앞부분이 같아도 안 합쳐진다', () {
      final data = AppData.empty().copyWith(
        seriesGroups: {
          'g1': const SeriesGroup(
            id: 'g1',
            title: '페이트 본가',
            posterUrl: '',
            mainIds: ['45845'],
            sideIds: ['72304'],
          ),
          'g2': const SeriesGroup(
            id: 'g2',
            title: '페이트 외전',
            posterUrl: '',
            mainIds: ['61415'],
            sideIds: ['229858'],
          ),
        },
      );
      final fake = makeAnime('229858', '페이트/스트레인지 페이크');

      final entries = foldSearchResults(data, [zero, apocrypha, ubw, fake]);

      expect(entries.map((entry) => entry.title), ['페이트 본가', '페이트 외전']);
    });

    // '진격의 거인'과 '진격의 거인: 더 파이널'처럼 원작 제목은 앞부분과 길이가
    // 같아 뒤에 공백이 없다.
    test('앞부분과 제목이 똑같은 작품도 들어간다', () {
      final aot2 = makeAnime('1429', '진격의 거인');
      final fin = makeAnime('90000', '진격의 거인: 더 파이널');

      expect(foldSearchResults(AppData.empty(), [fin, aot2]).length, 1);
    });

    // ':'이 '/'보다 앞에 있으면 부제까지 앞부분에 들어갔다.
    test('구분자는 제목에서 가장 앞에 오는 것을 쓴다', () {
      final side = makeAnime('1', '극장판 에버가든: 외전/추억');
      final main = makeAnime('2', '극장판 에버가든');

      expect(foldSearchResults(AppData.empty(), [side, main]).length, 1);
    });

    // '나의 행복한 결혼'과 '나의 히어로 아카데미아'가 붙으면 안 된다.
    test('구분자 없는 제목끼리는 서로 묶지 않는다', () {
      final mine = makeAnime('1', '나의 행복한 결혼');
      final hero = makeAnime('2', '나의 히어로 아카데미아');

      expect(
        foldSearchResults(AppData.empty(), [
          mine,
          hero,
        ]).every((entry) => !entry.isGroup),
        isTrue,
      );
    });
  });

  group('보관함 자동 묶기', () {
    final zero = makeAnime('45845', '페이트/제로');
    final ubw = makeAnime('61415', '페이트/스테이 나이트');
    final jjk = makeAnime('95479', '주술회전');

    AppData libraryWith({
      Map<String, SeriesGroup> groups = const {},
      Map<String, bool> unlinked = const {},
    }) => AppData.empty().copyWith(
      animeList: {'45845': zero, '61415': ubw, '95479': jjk},
      seriesGroups: groups,
      unlinkedAnime: unlinked,
    );

    test('묶어 두지 않아도 제목 앞부분이 같으면 한 칸이 된다', () {
      final entries = foldIntoSeries(libraryWith(), [zero, ubw, jjk]);

      expect(entries.length, 2);
      expect(entries.first.isGroup, isTrue);
      expect(entries.first.title, '페이트 시리즈');
      expect(entries.first.members.map((a) => a.id), ['45845', '61415']);
      expect(entries.last.title, '주술회전');
    });

    // 짐작한 칸은 저장된 그룹이 없다. 누를 곳을 화면이 정해 줘야 한다.
    test('짐작한 칸에는 저장된 그룹이 없다', () {
      final entries = foldIntoSeries(libraryWith(), [zero, ubw]);

      expect(entries.single.group, isNull);
      expect(entries.single.isGroup, isTrue);
    });

    test('묶음에서 뺀 작품은 다시 자동으로 묶이지 않는다', () {
      final entries = foldIntoSeries(libraryWith(unlinked: {'61415': true}), [
        zero,
        ubw,
        jjk,
      ]);

      expect(entries.length, 3);
      expect(entries.every((entry) => !entry.isGroup), isTrue);
    });

    // 저장된 묶음만으로 칸이 채워지면 누를 곳이 시리즈 화면으로 정해진다.
    test('저장된 묶음만 든 칸은 그룹 칸이 된다', () {
      final saved = const SeriesGroup(
        id: 'g1',
        title: '페이트 시리즈',
        mainIds: ['61415'],
        sideIds: ['45845'],
      );
      final entries = foldIntoSeries(libraryWith(groups: {'g1': saved}), [
        zero,
        ubw,
      ]);

      expect(entries.single.group?.id, 'g1');
      // 저장된 순서(본편 다음 외전)를 지킨다. 넘겨준 순서가 아니다.
      expect(entries.single.members.map((a) => a.id), ['61415', '45845']);
    });

    // 칸에 '시리즈 3'이라 적고 들어가면 2편만 있는 어긋남을 막는다.
    test('저장 묶음에 짐작한 작품이 섞이면 짐작 칸으로 둔다', () {
      final carnival = makeAnime('132848', '페이트 그랜드 카니발');
      final saved = const SeriesGroup(
        id: 'g1',
        title: '페이트 시리즈',
        mainIds: ['45845'],
        sideIds: ['61415'],
      );
      final data = AppData.empty().copyWith(
        animeList: {'45845': zero, '61415': ubw, '132848': carnival},
        seriesGroups: {'g1': saved},
      );
      final entries = foldIntoSeries(data, [zero, ubw, carnival]);

      expect(entries.single.group, isNull);
      expect(entries.single.title, '페이트 시리즈');
      expect(entries.single.members.length, 3);
    });
  });
}
