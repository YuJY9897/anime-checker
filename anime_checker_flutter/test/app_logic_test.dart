import 'dart:io';

import 'package:anime_checker_flutter/src/data/remote/api_client.dart';
import 'package:anime_checker_flutter/src/state/anime_query.dart';
import 'package:anime_checker_flutter/src/state/app_controller.dart';
import 'package:anime_checker_flutter/src/core/format/date_text.dart';
import 'package:anime_checker_flutter/src/core/format/genre_text.dart';
import 'package:anime_checker_flutter/src/data/local/local_repository.dart';
import 'package:anime_checker_flutter/src/data/models/models.dart';
import 'package:anime_checker_flutter/src/data/sample/sample_data.dart';
import 'package:anime_checker_flutter/src/features/home/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeRepository extends LocalRepository {
  AppData saved = AppData.empty();

  @override
  Future<AppData> load() async => saved;

  @override
  Future<void> save(AppData data) async {
    saved = data;
  }

  @override
  Future<File> exportBackup(AppData data) async {
    saved = data;
    return File('backup.json');
  }
}

/// 저장 파일이 깨진 상황을 흉내 낸다. 불러오기만 실패하고 저장은 세어 둔다.
class BrokenLoadRepository extends LocalRepository {
  int saveCount = 0;

  @override
  Future<AppData> load() async => throw const FormatException('저장 파일이 깨졌습니다.');

  @override
  Future<void> save(AppData data) async {
    saveCount += 1;
  }
}

/// 저장만 실패하는 상황을 흉내 낸다. 디스크가 가득 찼을 때처럼.
class BrokenSaveRepository extends LocalRepository {
  AppData saved = AppData.empty();

  @override
  Future<AppData> load() async => saved;

  @override
  Future<void> save(AppData data) async =>
      throw const FileSystemException('저장할 공간이 없습니다.');
}

/// 저장을 세는 저장소. 여러 작품을 한 번에 넣을 때 저장이 몇 번 일어나는지 본다.
class CountingRepository extends LocalRepository {
  AppData saved = AppData.empty();
  int saveCount = 0;

  @override
  Future<AppData> load() async => saved;

  @override
  Future<void> save(AppData data) async {
    saved = data;
    saveCount += 1;
  }
}

/// id마다 다른 상세를 주는 가짜. 극장판이 딸린 TV를 흉내 낸다.
class SeriesApiClient extends AnimeApiClient {
  SeriesApiClient(this.details);

  final Map<String, Anime> details;
  int calls = 0;

  @override
  bool get isConfigured => true;

  @override
  Future<Anime?> fetchAnime(String id) async {
    calls += 1;
    return details[id];
  }

  @override
  Future<List<Anime>> search(String query) async => const [];

  @override
  Future<List<Anime>> fetchNewAnime() async => const [];

  @override
  Future<List<NewsArticle>> fetchNews() async => const [];
}

class FakeApiClient extends AnimeApiClient {
  @override
  Future<List<Anime>> search(String query) async => const [];

  @override
  Future<List<Anime>> fetchNewAnime() async => const [];

  @override
  Future<List<NewsArticle>> fetchNews() async => const [];
}

class SyncApiClient extends AnimeApiClient {
  SyncApiClient(this.detail);

  final Anime detail;
  int calls = 0;

  @override
  bool get isConfigured => true;

  @override
  Future<Anime?> fetchAnime(String id) async {
    calls += 1;
    return detail;
  }

  @override
  Future<List<Anime>> search(String query) async => const [];

  @override
  Future<List<Anime>> fetchNewAnime() async => const [];

  @override
  Future<List<NewsArticle>> fetchNews() async => const [];
}

/// 갱신이 느린 서버를 흉내 낸다. 갱신 도중에 보관함을 바꿔 보려고 쓴다.
class SlowSyncApiClient extends SyncApiClient {
  SlowSyncApiClient(super.detail);

  @override
  Future<Anime?> fetchAnime(String id) async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    return super.fetchAnime(id);
  }
}

Anime airingAnime(List<Episode> episodes, {String id = '100'}) => Anime(
  id: id,
  title: '테스트 애니',
  originalTitle: '',
  posterUrl: '',
  genres: const [],
  status: '방영 중',
  weekday: '수요일',
  firstAirDate: '2026-01-07',
  seasons: [
    AnimeSeason(
      number: 1,
      name: '1기',
      subtitle: '',
      posterUrl: '',
      episodes: episodes,
    ),
  ],
  movies: const [],
  dropped: false,
);

void main() {
  test('airing anime picks up newly released episodes and titles', () async {
    final stored = airingAnime(const [
      Episode(number: 1, title: '출항', airDate: '2026-01-07'),
      Episode(number: 2, title: '2화', airDate: '2026-01-14'),
    ]);
    final fetched = airingAnime(const [
      Episode(number: 1, title: '출항', airDate: '2026-01-07'),
      Episode(number: 2, title: '에피소드 2', airDate: '2026-01-14'),
      Episode(number: 3, title: '새로 나온 화', airDate: '2026-01-21'),
    ]);
    final repo = FakeRepository()
      ..saved = AppData.empty().copyWith(
        animeList: {stored.id: stored},
        watchedEpisodes: {'100:s1:e1': true},
      );
    final api = SyncApiClient(fetched);
    final controller = AppController(repo, api);

    await controller.load();
    await controller.pendingEpisodeSync;

    final season = controller.data.animeList['100']!.seasons.first;
    expect(api.calls, 1);
    expect(season.episodes.length, 3);
    expect(season.episodes[2].title, '새로 나온 화');
    // 아직 제목이 안 나온 화는 기존 표기를 유지한다.
    expect(season.episodes[1].title, '2화');
    expect(controller.isEpisodeWatched('100', 1, 1), isTrue);
    expect(repo.saved.animeSyncedAt['100'], isNotNull);
  });

  test('anime added while syncing is not wiped by the sync commit', () async {
    final stored = airingAnime(const [
      Episode(number: 1, title: '출항', airDate: '2026-01-07'),
    ]);
    final repo = FakeRepository()
      ..saved = AppData.empty().copyWith(animeList: {stored.id: stored});
    final controller = AppController(repo, SlowSyncApiClient(stored));

    await controller.load();
    // 회차 갱신이 도는 중에 보관함에 작품을 추가한다.
    await controller.addAnime(airingAnime(const [], id: '200'));
    await controller.pendingEpisodeSync;

    expect(controller.data.animeList.containsKey('200'), isTrue);
    expect(repo.saved.animeList.containsKey('200'), isTrue);
  });

  test(
    'episode checked while syncing is not wiped by the sync commit',
    () async {
      final stored = airingAnime(const [
        Episode(number: 1, title: '출항', airDate: '2026-01-07'),
      ]);
      final repo = FakeRepository()
        ..saved = AppData.empty().copyWith(animeList: {stored.id: stored});
      final controller = AppController(repo, SlowSyncApiClient(stored));

      await controller.load();
      // 회차 갱신이 도는 중에 다른 작품의 화를 시청 완료로 체크한다.
      final other = airingAnime(const [
        Episode(number: 1, title: '출항', airDate: '2026-01-07'),
      ], id: '200');
      await controller.addAnime(other);
      await controller.setEpisodeWatched(
        other,
        other.seasons.first,
        other.seasons.first.episodes.first,
        true,
      );
      await controller.pendingEpisodeSync;

      expect(controller.isEpisodeWatched('200', 1, 1), isTrue);
      expect(repo.saved.watchedEpisodes['200:s1:e1'], isTrue);
    },
  );

  test('recently synced anime is not fetched again', () async {
    final stored = airingAnime(const [
      Episode(number: 1, title: '출항', airDate: '2026-01-07'),
    ]);
    final repo = FakeRepository()
      ..saved = AppData.empty().copyWith(
        animeList: {stored.id: stored},
        animeSyncedAt: {'100': DateTime.now().toIso8601String()},
      );
    final api = SyncApiClient(stored);
    final controller = AppController(repo, api);

    await controller.load();
    await controller.pendingEpisodeSync;

    expect(api.calls, 0);
  });

  test('episode label hides auto generated titles', () {
    expect(
      episodeLabel(const Episode(number: 12, title: '에피소드 12', airDate: '')),
      '12화',
    );
    expect(
      episodeLabel(const Episode(number: 12, title: 'Episode 12', airDate: '')),
      '12화',
    );
    expect(
      episodeLabel(const Episode(number: 12, title: '결전', airDate: '')),
      '12화 : 결전',
    );
  });

  test('watching one episode completes previous episodes', () async {
    final repo = FakeRepository()..saved = sampleAppData();
    final controller = AppController(repo, FakeApiClient());
    await controller.load();
    final anime = controller.allAnime.first;
    final season = anime.seasons.first;

    await controller.setEpisodeWatched(anime, season, season.episodes[2], true);

    expect(controller.isEpisodeWatched(anime.id, season.number, 1), isTrue);
    expect(controller.isEpisodeWatched(anime.id, season.number, 2), isTrue);
    expect(controller.isEpisodeWatched(anime.id, season.number, 3), isTrue);
    expect(controller.isEpisodeWatched(anime.id, season.number, 4), isFalse);
  });

  test('unwatching one episode clears following episodes', () async {
    final repo = FakeRepository()..saved = sampleAppData();
    final controller = AppController(repo, FakeApiClient());
    await controller.load();
    final anime = controller.allAnime.first;
    final season = anime.seasons.first;

    await controller.setEpisodeWatched(anime, season, season.episodes[4], true);
    await controller.setEpisodeWatched(
      anime,
      season,
      season.episodes[2],
      false,
    );

    expect(controller.isEpisodeWatched(anime.id, season.number, 1), isTrue);
    expect(controller.isEpisodeWatched(anime.id, season.number, 2), isTrue);
    expect(controller.isEpisodeWatched(anime.id, season.number, 3), isFalse);
    expect(controller.isEpisodeWatched(anime.id, season.number, 5), isFalse);
  });

  test('season watched count is calculated per season', () async {
    final repo = FakeRepository()..saved = sampleAppData();
    final controller = AppController(repo, FakeApiClient());
    await controller.load();
    final anime = controller.allAnime.first;
    final season = anime.seasons.first;

    await controller.setEpisodeWatched(anime, season, season.episodes[2], true);

    expect(controller.watchedCountForSeason(anime, season), 3);
    expect(season.episodes.length, greaterThanOrEqualTo(3));
  });

  test('adding a wished anime to library removes it from wish list', () async {
    final repo = FakeRepository();
    final controller = AppController(repo, FakeApiClient());
    final anime = sampleNewAnime().first;
    await controller.addWish(anime);
    expect(controller.isWished(anime.id), isTrue);

    await controller.addAnime(anime);

    expect(controller.isInLibrary(anime.id), isTrue);
    expect(controller.isWished(anime.id), isFalse);
  });

  // 찜과 보관함은 같이 못 든다. 화면들이 보관함 작품의 찜 버튼을 꺼 두는
  // 근거가 이거다. 이 가드가 빠지면 눌리는데 아무 일도 없는 버튼이 된다.
  test('보관함에 있는 작품은 찜에 들어가지 않는다', () async {
    final controller = AppController(FakeRepository(), FakeApiClient());
    final anime = sampleNewAnime().first;
    await controller.addAnime(anime);

    await controller.toggleWish(anime);

    expect(controller.isWished(anime.id), isFalse);
  });

  // 저장이 실패했는데 메모리만 새 값으로 두면, 화면에는 추가된 것처럼
  // 보이고 파일에는 안 들어간 상태가 남는다. 그 값은 다음 저장이 성공할 때
  // 사용자가 보지 못한 채 함께 파일로 들어간다.
  test('저장이 실패하면 메모리 상태도 되돌린다', () async {
    final controller = AppController(BrokenSaveRepository(), FakeApiClient());
    final anime = sampleNewAnime().first;

    await expectLater(
      controller.addAnime(anime),
      throwsA(isA<FileSystemException>()),
    );
    expect(controller.allAnime, isEmpty, reason: '저장 못 한 작품이 화면에 남으면 안 된다');
  });

  test('anime notes and dropped reasons are saved in app data', () async {
    final repo = FakeRepository()..saved = sampleAppData();
    final controller = AppController(repo, FakeApiClient());
    await controller.load();
    final anime = controller.allAnime.first;

    await controller.setAnimeNote(anime.id, '2기부터 다시 보기');
    await controller.toggleDropped(anime.id);
    await controller.setDroppedReason(anime.id, '자막 대기');

    expect(controller.animeNote(anime.id), '2기부터 다시 보기');
    expect(controller.droppedReason(anime.id), '자막 대기');
    expect(repo.saved.animeNotes[anime.id], '2기부터 다시 보기');
    expect(repo.saved.droppedReasons[anime.id], '자막 대기');
  });

  // 쓰이지 않던 설정 두 개(includeDroppedInSchedule, inferScheduleWeekday)를
  // 뺐다. 그 키가 남아 있는 예전 백업도 그대로 읽혀야 한다.
  test('없앤 설정이 들어 있는 예전 백업도 읽힌다', () {
    final data = AppData.fromJson({
      'animeList': {},
      'watchedEpisodes': {},
      'settings': {
        'librarySort': 'recent',
        'showPosterImages': false,
        'includeDroppedInSchedule': false,
        'inferScheduleWeekday': false,
        'darkMode': false,
      },
      'updatedAt': DateTime.now().toIso8601String(),
      'backupVersion': 1,
    });

    expect(data.settings.librarySort, 'recent');
    expect(data.settings.showPosterImages, isFalse);
    expect(data.settings.darkMode, isFalse);
    expect(
      data.settings.toJson().containsKey('includeDroppedInSchedule'),
      isFalse,
    );
  });

  test('older backups without notes still load', () {
    final data = AppData.fromJson({
      'animeList': {},
      'watchedEpisodes': {},
      'watchedMovies': {},
      'wishList': {},
      'dropped': {},
      'updatedAt': DateTime.now().toIso8601String(),
      'backupVersion': 1,
    });

    expect(data.animeNotes, isEmpty);
    expect(data.droppedReasons, isEmpty);
    // 「큰 표지로 보기」 기본값을 끔으로 바꿨다. 작은 표지 한 줄 목록이
    // 한 화면에 더 많이 담긴다. 이 키가 없던 옛 백업도 끔으로 열린다.
    expect(data.settings.showPosterImages, isFalse);
    expect(data.settings.showNewsImages, isTrue);
    // 기본값을 다크로 바꿨다. 앱 화면이 어두운 바탕을 전제로 짜여 있어서,
    // 설정이 없는 상태로 시작하면 밝은 테마가 나와 의도한 모습이 아니었다.
    expect(data.settings.darkMode, isTrue);
  });

  test('today targets show each anime only once', () async {
    final repo = FakeRepository()..saved = sampleAppData();
    final controller = AppController(repo, FakeApiClient());
    await controller.load();

    final targetIds = controller.todayTargets
        .map((target) => target.anime.id)
        .toList();

    expect(targetIds.toSet().length, targetIds.length);
  });

  test(
    'today targets include old unwatched episodes and skip future episodes',
    () async {
      final today = DateTime.now();
      final old = today.subtract(const Duration(days: 30));
      final future = today.add(const Duration(days: 7));
      String iso(DateTime date) =>
          '${date.year.toString().padLeft(4, '0')}-'
          '${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')}';
      final anime = Anime(
        id: 'window',
        title: '기간 테스트',
        originalTitle: '',
        posterUrl: '',
        genres: const ['드라마'],
        status: 'Ended',
        weekday: '',
        firstAirDate: iso(old),
        seasons: [
          AnimeSeason(
            number: 1,
            name: '1기',
            subtitle: '',
            posterUrl: '',
            episodes: [
              Episode(number: 1, title: '오래된 화', airDate: iso(old)),
              Episode(number: 2, title: '미래 화', airDate: iso(future)),
            ],
          ),
        ],
        movies: const [],
        dropped: false,
      );
      final repo = FakeRepository()
        ..saved = AppData.empty().copyWith(animeList: {'window': anime});
      final controller = AppController(repo, FakeApiClient());
      await controller.load();

      expect(controller.todayTargets.single.episode.number, 1);
    },
  );

  // TMDB는 다음 기수가 예정된 작품을 완결작과 똑같이 'Returning Series'로
  // 두지 않는다. 그래서 상태만 보면 기수가 끝난 지 몇 달 지난 작품도 계속
  // '방영중'으로 나왔다. 주술회전 3기는 2026-03-27에 끝났는데 상태는 아직
  // Returning Series다.
  group('방영 상태 라벨', () {
    Anime make({required String status, required String lastAirDate}) => Anime(
      id: 'x',
      title: '작품',
      originalTitle: '',
      posterUrl: '',
      genres: const [],
      status: status,
      weekday: '',
      firstAirDate: '2020-10-03',
      seasons: [
        AnimeSeason(
          number: 1,
          name: '1기',
          subtitle: '',
          posterUrl: '',
          episodes: [Episode(number: 1, title: '1화', airDate: lastAirDate)],
        ),
      ],
      movies: const [],
      dropped: false,
    );

    final now = DateTime(2026, 11, 16);

    test('기수가 끝났고 다음 기수가 예정이면 방영중이 아니다', () {
      final anime = make(status: 'Returning Series', lastAirDate: '2026-03-27');
      expect(animeStatusLabel(anime, now: now), '다음 기수 예정');
    });

    test('최근에 새 화가 나왔으면 방영중이다', () {
      final anime = make(status: 'Returning Series', lastAirDate: '2026-11-14');
      expect(animeStatusLabel(anime, now: now), '방영중');
    });

    test('완전히 끝난 작품은 완결로 둔다', () {
      final anime = make(status: 'Ended', lastAirDate: '2021-03-27');
      expect(animeStatusLabel(anime, now: now), '완결');
    });
  });

  // 예전에는 오래된 순이라, 몇 년 전 작품이 맨 위에 있고 어제 올라온 화가
  // 아래로 밀렸다. 새 화가 최근에 나온 작품이 위로 와야 한다.
  test('이어볼 목록은 새 화가 최근에 나온 작품부터 보여준다', () async {
    Anime make(String id, String title, String airDate) => Anime(
      id: id,
      title: title,
      originalTitle: '',
      posterUrl: '',
      genres: const ['드라마'],
      status: 'Returning Series',
      weekday: '',
      firstAirDate: airDate,
      seasons: [
        AnimeSeason(
          number: 1,
          name: '1기',
          subtitle: '',
          posterUrl: '',
          episodes: [Episode(number: 1, title: '1화', airDate: airDate)],
        ),
      ],
      movies: const [],
      dropped: false,
    );

    final repo = FakeRepository()
      ..saved = AppData.empty().copyWith(
        animeList: {
          'old': make('old', '오래된 작품', '2006-01-10'),
          'new': make('new', '최근 작품', '2026-11-15'),
          'mid': make('mid', '중간 작품', '2023-11-16'),
        },
      );
    final controller = AppController(repo, FakeApiClient());
    await controller.load();

    expect(controller.todayTargets.map((target) => target.anime.id).toList(), [
      'new',
      'mid',
      'old',
    ]);
  });

  // 마슐은 TMDB 상태가 Returning Series이고 시즌 1의 마지막 화가 2027-01-10
  // 예정으로 들어 있다. 예전 airsAroundNow는 아래쪽 경계만 봐서, 몇 달 뒤
  // 예정 화 하나만 있어도 '지금 방영중'이 됐고 편성표에서 빠지지 않았다.
  test('몇 달 뒤 예정 화만 있는 작품은 방영중이 아니다', () {
    Anime make(String lastAirDate) => Anime(
      id: 'mashle',
      title: '마슐',
      originalTitle: '',
      posterUrl: '',
      genres: const [],
      status: 'Returning Series',
      weekday: '토요일',
      firstAirDate: '2023-04-08',
      seasons: [
        AnimeSeason(
          number: 1,
          name: '시즌 1',
          subtitle: '',
          posterUrl: '',
          episodes: [Episode(number: 1, title: '1화', airDate: lastAirDate)],
        ),
      ],
      movies: const [],
      dropped: false,
    );

    final now = DateTime(2026, 11, 28);

    expect(
      isOnAirThisWeek(make('2027-01-10'), now: now),
      isFalse,
      reason: '43일 뒤 예정 화는 지금 방영중이 아니다',
    );
    expect(
      isOnAirThisWeek(make('2026-11-25'), now: now),
      isTrue,
      reason: '사흘 전에 나온 화는 방영중이다',
    );
    expect(
      isOnAirThisWeek(make('2026-12-05'), now: now),
      isTrue,
      reason: '이레 뒤 예정 화는 방영중이다',
    );
  });

  // 깨진 저장 파일 위에 빈 보관함을 덮어쓰면 기록이 영구히 날아간다.
  // 불러오기가 실패한 동안에는 저장을 막고, 복원·초기화만 통과시킨다.
  test('불러오기가 실패하면 저장을 막고 복원만 통과시킨다', () async {
    final repo = BrokenLoadRepository();
    final controller = AppController(repo, FakeApiClient());
    await controller.load();

    expect(controller.error, isNotNull, reason: '실패를 화면에 알려야 한다');

    await controller.updateSettings(
      controller.settings.copyWith(darkMode: true),
    );
    expect(repo.saveCount, 0, reason: '실패 상태에서 덮어쓰면 안 된다');

    await controller.restoreBackup(
      AppData.empty().copyWith(animeNotes: {'1': '메모'}),
    );
    expect(repo.saveCount, 1, reason: '복원은 통과해야 빠져나올 수 있다');
    expect(controller.error, isNull);
  });

  // 방영 판정은 앞뒤 14일로 하면서 요일은 창 밖 예정 화에서 가져오면,
  // 작품이 편성표에서 사라지는 대신 엉뚱한 요일 칸에 올라간다.
  // 2026-12-05는 토요일, 2027-01-10은 일요일이다.
  test('저장 요일이 없으면 창 안의 회차에서만 요일을 뽑는다', () async {
    final anime = Anime(
      id: 'infer',
      title: '요일 추론',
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
          episodes: [
            Episode(number: 1, title: '1화', airDate: '2026-12-05'),
            Episode(number: 2, title: '2화', airDate: '2027-01-10'),
          ],
        ),
      ],
      movies: const [],
      dropped: false,
    );
    final repo = FakeRepository()
      ..saved = AppData.empty().copyWith(animeList: {'infer': anime});
    final controller = AppController(repo, FakeApiClient());
    await controller.load();

    final schedule = controller.scheduleByWeekdayAt(DateTime(2026, 11, 28));

    expect(
      schedule['토요일']?.map((a) => a.id),
      contains('infer'),
      reason: '이레 뒤 토요일 회차가 창 안이다',
    );
    expect(
      schedule['일요일']?.map((a) => a.id) ?? const [],
      isNot(contains('infer')),
      reason: '43일 뒤 일요일 회차는 창 밖이라 요일을 주면 안 된다',
    );
  });

  // 보류는 '지금 안 본다'는 뜻이다. 편성표에 남아 있으면 보류가 아니다.
  // 예전에는 '보류' 라벨을 붙여 함께 보여줬는데 그게 혼란스러웠다.
  test('schedule excludes dropped anime and ended anime', () async {
    final airing = Anime(
      id: 'airing',
      title: '방영중 보류작',
      originalTitle: '',
      posterUrl: '',
      genres: const ['드라마'],
      status: 'Returning Series',
      weekday: '매주 화요일',
      firstAirDate: '2026-04-01',
      seasons: const [],
      movies: const [],
      dropped: false,
    );
    final ended = Anime(
      id: 'ended',
      title: '완결 작품',
      originalTitle: '',
      posterUrl: '',
      genres: const ['드라마'],
      status: '방영 종료',
      weekday: '화요일',
      firstAirDate: '2025-01-01',
      seasons: const [],
      movies: const [],
      dropped: false,
    );
    final repo = FakeRepository()
      ..saved = AppData.empty().copyWith(
        animeList: {'airing': airing, 'ended': ended},
        dropped: {'airing': true},
      );
    final controller = AppController(repo, FakeApiClient());
    await controller.load();

    final tuesday = controller.scheduleByWeekday['화요일'] ?? const [];

    expect(tuesday.map((anime) => anime.id), isNot(contains('airing')));
    expect(tuesday.map((anime) => anime.id), isNot(contains('ended')));
  });

  test('마지막 화가 오래된 작품은 편성표에 넣지 않는다', () async {
    // TMDB가 완결작도 'Returning Series'로 두는 탓에 상태만 보면
    // 다 끝난 작품이 요일 편성표에 영영 남는다.
    final finished = Anime(
      id: 'finished',
      title: '완결됐지만 상태가 안 바뀐 작품',
      originalTitle: '',
      posterUrl: '',
      genres: const ['드라마'],
      status: 'Returning Series',
      weekday: '금요일',
      firstAirDate: '2023-09-29',
      seasons: const [
        AnimeSeason(
          number: 1,
          name: '1기',
          subtitle: '',
          posterUrl: '',
          episodes: [Episode(number: 1, title: '1화', airDate: '2024-03-22')],
        ),
      ],
      movies: const [],
      dropped: false,
    );
    final repo = FakeRepository()
      ..saved = AppData.empty().copyWith(animeList: {'finished': finished});
    final controller = AppController(repo, FakeApiClient());
    await controller.load();

    final friday = controller.scheduleByWeekday['금요일'] ?? const [];
    expect(friday.map((anime) => anime.id), isNot(contains('finished')));
  });

  test(
    'search falls back to local library when api is not configured',
    () async {
      final repo = FakeRepository()..saved = sampleAppData();
      final controller = AppController(repo, FakeApiClient());
      await controller.load();

      await controller.search('던전');

      expect(
        controller.searchResults.map((anime) => anime.title),
        contains('던전밥'),
      );
    },
  );

  // TMDB는 공백으로 나뉜 단어의 앞부분부터 맞춘다. 보관함 안에서까지
  // 띄어쓰기를 정확히 맞춰야 하면 한 글자 차이로 못 찾는다.
  test('띄어쓰기가 달라도 보관함에서 찾는다', () async {
    final repo = FakeRepository()..saved = sampleAppData();
    final controller = AppController(repo, FakeApiClient());
    await controller.load();
    final target = controller.allAnime.firstWhere(
      (anime) => anime.title.contains(' '),
    );

    await controller.search(target.title.replaceAll(' ', ''));

    expect(
      controller.searchResults.map((item) => item.id),
      contains(target.id),
    );
  });

  test('local search also matches anime id', () async {
    final repo = FakeRepository()..saved = sampleAppData();
    final controller = AppController(repo, FakeApiClient());
    await controller.load();
    final anime = controller.allAnime.first;

    await controller.search(anime.id);

    expect(controller.searchResults.map((item) => item.id), contains(anime.id));
  });

  test('new anime air date and status are displayed on separate lines', () {
    expect(formatNewAnimeAirDate('2026-07-10'), '방영일: 2026.07.10.');
    expect(
      animeAiringStatusLabel('2026-07-10', now: DateTime(2026, 6, 29)),
      '방영예정',
    );
    expect(animeAiringStatusLabel('2026-06-10', status: 'Ended'), '완결');
    expect(
      animeAiringStatusLabel('2026-06-10', status: 'Returning Series'),
      '방영중',
    );
    // 검색 응답에는 status가 없다. 날짜가 과거라는 이유만으로 방영중이라고
    // 하면 2004년 완결작까지 방영중으로 보인다.
    expect(animeAiringStatusLabel('2004-10-03'), '정보 확인 중');
    expect(isAnimeCurrentlyAiring('2004-10-03'), isFalse);
    expect(
      isAnimeCurrentlyAiring('2026-06-10', status: 'Returning Series'),
      isTrue,
    );
    expect(isAnimeCurrentlyAiring('2026-06-10', status: 'Ended'), isFalse);
    expect(
      isAnimeCurrentlyAiring('2026-07-10', now: DateTime(2026, 6, 29)),
      isFalse,
    );
  });

  test('iso news dates are displayed as stored dates', () {
    expect(formatStoredDate('2026-06-19T04:07:07.000Z'), '2026.06.19.');
  });

  test('animation genre and unknown labels are hidden from compact cards', () {
    expect(visibleGenres(['애니메이션', '드라마', 'Animation', '코미디']), ['드라마', '코미디']);
    expect(hasUsefulText('???'), isFalse);
    expect(hasUsefulText('금요일'), isTrue);
  });

  group('자동 묶기에서 뺀 작품', () {
    Future<AppController> controllerWithFate() async {
      final controller = AppController(FakeRepository(), FakeApiClient());
      await controller.addAnime(makeTestAnime('45845', '페이트/제로'));
      await controller.addAnime(makeTestAnime('61415', '페이트/스테이 나이트'));
      return controller;
    }

    test('묶음에서 빼면 기록이 남아 다시 묶이지 않는다', () async {
      final controller = await controllerWithFate();
      await controller.linkSeriesAll(
        animeIds: ['45845', '61415'],
        title: '페이트 시리즈',
      );

      await controller.removeFromSeries('61415');

      expect(controller.data.unlinkedAnime['61415'], isTrue);
      final entries = controller.foldIntoSeries(controller.libraryAnime);
      expect(entries.every((entry) => !entry.isGroup), isTrue);
    });

    test('직접 다시 묶으면 뺀 기록이 풀린다', () async {
      final controller = await controllerWithFate();
      await controller.linkSeriesAll(
        animeIds: ['45845', '61415'],
        title: '페이트 시리즈',
      );
      await controller.removeFromSeries('61415');

      await controller.linkSeries(anchorId: '45845', otherId: '61415');

      expect(controller.data.unlinkedAnime.containsKey('61415'), isFalse);
    });

    // 멤버 수만큼 저장하면 중간에 한 개짜리 묶음이 끼어 그룹이 지워진다.
    test('한 번에 묶으면 셋이 한 묶음으로 남는다', () async {
      final controller = await controllerWithFate();
      await controller.addAnime(makeTestAnime('132848', '페이트 그랜드 카니발'));

      final id = await controller.linkSeriesAll(
        animeIds: ['45845', '61415', '132848'],
        title: '페이트 시리즈',
      );

      expect(controller.data.seriesGroups[id]?.allIds.length, 3);
      expect(controller.data.seriesGroups.length, 1);
    });
  });

  group('시리즈 전부 추가', () {
    // 극장판이 딸린 TV 두 편. 두 기수가 같은 극장판을 가리키는 흔한 꼴이다.
    (CountingRepository, SeriesApiClient, List<Anime>) fixture() {
      const movie = AnimeMovie(
        id: '501',
        title: '페이트 극장판',
        posterUrl: '',
        releaseDate: '2017-10-14',
        runtime: 0,
      );
      final one = makeTestAnime('1', '페이트/제로');
      final two = makeTestAnime('2', '페이트/스테이 나이트');
      final details = {
        '1': withMovies(one, const [movie]),
        '2': withMovies(two, const [movie]),
      };
      return (CountingRepository(), SeriesApiClient(details), [one, two]);
    }

    test('TV와 딸린 극장판을 함께 넣고, 같은 극장판은 한 번만 넣는다', () async {
      final (repo, api, members) = fixture();
      final controller = AppController(repo, api);

      await controller.addSeries(members);

      expect(controller.isInLibrary('1'), isTrue);
      expect(controller.isInLibrary('2'), isTrue);
      expect(
        controller.isInLibrary('movie-501'),
        isTrue,
        reason: '검색에 안 나오는 극장판이 상세를 타고 들어와야 한다',
      );
      expect(
        controller.libraryAnime.length,
        3,
        reason: '두 기수가 가리킨 같은 극장판이 두 번 들어가면 안 된다',
      );
      expect(
        controller.data.animeList['movie-501']?.isMovie,
        isTrue,
        reason: '극장판으로 표시돼야 보관함 칩과 새 화 필터에 걸린다',
      );
    });

    test('작품이 몇이든 저장은 한 번만 한다', () async {
      final (repo, api, members) = fixture();
      final controller = AppController(repo, api);

      await controller.addSeries(members);

      expect(repo.saveCount, 1, reason: '작품마다 저장하면 중간에 끊겼을 때 반만 든 보관함이 남는다');
    });

    test('이미 있는 작품은 다시 받아 오지 않는다', () async {
      final (repo, api, members) = fixture();
      final controller = AppController(repo, api);

      await controller.addAnime(members.first);
      final before = api.calls;
      await controller.addSeries(members);

      expect(api.calls - before, 1, reason: '남은 한 편만 받아야 한다');
    });
  });

  group('새 화 정렬', () {
    final a = target('가', '2026-01-10');
    final b = target('나', '2026-03-20');
    final unknown = target('다', '');
    // todayTargets가 주는 차례: 새 화가 최근인 것부터, 날짜를 모르는 것은 뒤.
    final given = [b, a, unknown];

    List<String> titlesOf(NewEpisodeSort sort) => sortNewEpisodes(
      given,
      sort,
      AppController(FakeRepository(), FakeApiClient()),
    ).map((t) => t.anime.title).toList();

    test('최신순은 받은 차례 그대로', () {
      expect(titlesOf(NewEpisodeSort.recentEpisode), ['나', '가', '다']);
    });

    test('오래된순에서 날짜를 모르는 작품이 맨 위로 오지 않는다', () {
      expect(
        titlesOf(NewEpisodeSort.oldestEpisode),
        ['가', '나', '다'],
        reason: '단순히 뒤집으면 날짜 모르는 작품이 1등이 된다',
      );
    });

    test('제목순', () {
      expect(titlesOf(NewEpisodeSort.title), ['가', '나', '다']);
    });
  });

  group('극장판 시청 기록', () {
    test('TV 상세에서 체크한 극장판이 보관함 극장판에도 보인다', () async {
      final controller = AppController(CountingRepository(), FakeApiClient());

      // TV 상세의 극장판 칸은 TMDB id를 그대로 쓴다.
      await controller.toggleMovieWatched('501');

      expect(
        controller.isMovieWatched('movie-501'),
        isTrue,
        reason: '보관함에 든 같은 극장판이 안 본 것으로 보이면 안 된다',
      );
    });

    test('보관함 극장판에서 체크한 것이 TV 상세에도 보인다', () async {
      final controller = AppController(CountingRepository(), FakeApiClient());

      await controller.toggleMovieWatched('movie-501');

      expect(controller.isMovieWatched('501'), isTrue);
    });

    test('극장판 진행률은 회차 대신 봤는지로 적는다', () async {
      final controller = AppController(CountingRepository(), FakeApiClient());
      final movie = asMovie(makeTestAnime('movie-501', '페이트 극장판'));

      expect(
        controller.progressLabel(movie),
        '아직 안 봤어요',
        reason: '회차가 없다고 정보 확인 중이라고 하면 안 된다',
      );

      await controller.toggleMovieWatched(movie.id);
      expect(controller.progressLabel(movie), '봤어요');
    });
  });
}

Anime makeTestAnime(String id, String title) => Anime(
  id: id,
  title: title,
  originalTitle: '',
  posterUrl: '',
  genres: const [],
  status: 'Ended',
  weekday: '',
  firstAirDate: '',
  seasons: const [],
  movies: const [],
  dropped: false,
);

/// Anime.copyWith는 dropped만 바꾸므로, 극장판을 붙인 상세는 새로 만든다.
Anime withMovies(Anime anime, List<AnimeMovie> movies) => Anime(
  id: anime.id,
  title: anime.title,
  originalTitle: anime.originalTitle,
  posterUrl: anime.posterUrl,
  genres: anime.genres,
  status: anime.status,
  weekday: anime.weekday,
  firstAirDate: anime.firstAirDate,
  seasons: anime.seasons,
  movies: movies,
  dropped: anime.dropped,
);

/// 극장판으로 표시한 사본. copyWith는 dropped만 바꾼다.
Anime asMovie(Anime anime) => Anime(
  id: anime.id,
  title: anime.title,
  originalTitle: anime.originalTitle,
  posterUrl: anime.posterUrl,
  genres: anime.genres,
  status: '영화',
  weekday: '',
  firstAirDate: anime.firstAirDate,
  seasons: const [],
  movies: const [],
  dropped: false,
  isMovie: true,
);

EpisodeTarget target(String title, String airDate) => EpisodeTarget(
  anime: makeTestAnime('t-$title', title),
  season: AnimeSeason(
    number: 1,
    name: '시즌 1',
    subtitle: '',
    posterUrl: '',
    episodes: [Episode(number: 1, title: '1화', airDate: airDate)],
  ),
  episode: Episode(number: 1, title: '1화', airDate: airDate),
);
