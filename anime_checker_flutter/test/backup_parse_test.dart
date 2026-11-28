import 'dart:io';

import 'package:anime_checker_flutter/src/data/local/local_repository.dart';
import 'package:anime_checker_flutter/src/data/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final repo = LocalRepository();

  test('정상 백업은 그대로 복원된다', () {
    final source = AppData.empty().copyWith(
      watchedEpisodes: {'100:s1:e1': true},
      animeNotes: {'100': '메모'},
    );

    final restored = repo.parseBackup(source.toPrettyJson());

    expect(restored.watchedEpisodes['100:s1:e1'], isTrue);
    expect(restored.animeNotes['100'], '메모');
  });

  // 묶음은 보여주는 방식일 뿐이지만, 백업에 안 실리면 복원했을 때 묶음이
  // 통째로 사라진다. 기록은 남아도 정리해 둔 것이 날아간다.
  test('시리즈 묶음도 백업에 실려 복원된다', () {
    final source = AppData.empty().copyWith(
      watchedEpisodes: {'1429:s1:e1': true},
      seriesGroups: {
        'g1': const SeriesGroup(
          id: 'g1',
          title: '진격의 거인 시리즈',
          mainIds: ['1429'],
          sideIds: ['63510'],
        ),
      },
    );

    final restored = repo.parseBackup(source.toPrettyJson());
    final group = restored.seriesGroups['g1'];

    expect(group, isNotNull);
    expect(group!.title, '진격의 거인 시리즈');
    expect(group.mainIds, ['1429']);
    expect(group.sideIds, ['63510']);
    // 묶음이 실려도 시청 기록 좌표는 그대로여야 한다.
    expect(restored.watchedEpisodes['1429:s1:e1'], isTrue);
  });

  // 1.0.13까지의 백업에는 seriesGroups 키가 없다. 그 파일도 열려야 한다.
  test('묶음 키가 없던 옛 백업도 열린다', () {
    final old = AppData.empty().copyWith(
      watchedEpisodes: {'1429:s1:e1': true},
    );
    final json = old.toPrettyJson().replaceAll('"seriesGroups": {},', '');

    final restored = repo.parseBackup(json);

    expect(restored.seriesGroups, isEmpty);
    expect(restored.watchedEpisodes['1429:s1:e1'], isTrue);
  });

  test('JSON이 아니면 형식 오류를 알린다', () {
    expect(() => repo.parseBackup('그냥 텍스트'), throwsFormatException);
  });

  test('다른 앱의 JSON은 거부한다', () {
    expect(() => repo.parseBackup('{"foo": 1}'), throwsFormatException);
  });

  test('JSON 배열은 거부한다', () {
    expect(() => repo.parseBackup('[1, 2, 3]'), throwsFormatException);
  });

  // 깨진 저장 파일을 지우고 새로 쓰면 되돌릴 방법이 없다. 읽기 실패는
  // 조용히 빈 보관함으로 넘어가지 말고 실패로 올라와야 한다.
  test('깨진 저장 파일은 조용히 빈 보관함이 되지 않는다', () async {
    final dir = await Directory.systemTemp.createTemp('anime-broken');
    final file = File('${dir.path}/anime_checker_data.json');
    await file.writeAsString('{"animeList": ');

    final probe = _FixedPathRepository(file);

    await expectLater(probe.load(), throwsFormatException);
    expect(await file.exists(), isFalse, reason: '원본은 옆으로 옮겨 둔다');
    final kept = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('.broken-'))
        .toList();
    expect(kept, hasLength(1), reason: '원본을 지우지 않고 남겨야 한다');
    expect(await kept.first.readAsString(), '{"animeList": ');

    await dir.delete(recursive: true);
  });
}

/// 저장 위치만 시험용 경로로 바꾼다. 읽고 쓰는 방식은 실제와 같다.
class _FixedPathRepository extends LocalRepository {
  _FixedPathRepository(this.file);

  final File file;

  @override
  Future<File> dataFileForTest() async => file;
}
