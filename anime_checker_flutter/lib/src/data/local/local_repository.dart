import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/models.dart';
import '../sample/sample_data.dart';

class LocalRepository {
  static const _fileName = 'anime_checker_data.json';

  // 웹 미리보기 전용: 파일 시스템 대신 인메모리 저장(영속성 없음).
  AppData? _webCache;

  /// 저장 파일 경로. 시험에서 임시 폴더로 바꿔 끼우려고 열어 둔다.
  @visibleForTesting
  Future<File> dataFileForTest() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  Future<AppData> load() async {
    if (kIsWeb) return _webCache ??= sampleAppData();
    final file = await dataFileForTest();
    if (!await file.exists()) {
      // 깨진 저장본을 옆으로 치워 둔 적이 있으면 처음 설치한 것이 아니다.
      // 그때 샘플을 만들어 저장하면 그 샘플이 정식 저장본이 되어, 치워 둔
      // 기록으로 돌아갈 길이 사라진다. 파일이 없는 이유를 먼저 가린다.
      if (await _hasKeptBroken(file)) {
        throw const FormatException(_brokenMessage);
      }
      final data = sampleAppData();
      await save(data);
      return data;
    }
    final raw = await file.readAsString();
    if (raw.trim().isEmpty) return AppData.empty();
    try {
      return AppData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      // 내용이 깨졌으면 빈 보관함으로 열어 주지 않는다. 그대로 열면 다음
      // 저장이 실제 기록을 덮어써 되돌릴 방법이 없어진다. 원본을 옆으로
      // 옮겨 두고 실패를 알린다.
      final kept =
          '${file.path}.broken-'
          '${DateTime.now().millisecondsSinceEpoch}';
      try {
        await file.rename(kept);
      } catch (_) {
        // 옮기는 것까지 실패하면 원본은 그대로 남는다. 어차피 저장을
        // 막아야 하므로 아래에서 실패로 알린다.
      }
      throw const FormatException(_brokenMessage);
    }
  }

  static const _brokenMessage =
      '저장 파일이 깨져 보관함을 열지 못했습니다. 원본은 지우지 않고 따로 보관했습니다.';

  /// 치워 둔 깨진 저장본이 하나라도 남아 있는지 본다.
  Future<bool> _hasKeptBroken(File file) async {
    final dir = file.parent;
    if (!await dir.exists()) return false;
    final prefix = '${file.path}.broken-';
    return dir.list().any((entry) => entry.path.startsWith(prefix));
  }

  /// 저장이 겹치면 같은 임시 파일을 두고 다투다 rename이 실패한다.
  /// 들어온 순서대로 하나씩 쓴다.
  Future<void> _queue = Future<void>.value();

  Future<void> save(AppData data) {
    if (kIsWeb) {
      _webCache = data;
      return Future<void>.value();
    }
    final next = _queue.then((_) => _write(data));
    // 한 번 실패해도 다음 저장까지 막히지 않게 체인에서는 오류를 흘린다.
    _queue = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<void> _write(AppData data) async {
    final file = await dataFileForTest();
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(data.toPrettyJson(), flush: true);
    try {
      // 안드로이드(POSIX)에서는 같은 폴더 덮어쓰기 rename이 원자적이다.
      // 예전처럼 원본을 먼저 지우면 그 틈에 앱이 죽었을 때 파일이 없는 채로
      // 남고, 다음 실행에서 load()가 샘플 데이터를 그대로 저장해 버린다.
      await temp.rename(file.path);
    } on FileSystemException {
      // 윈도우는 덮어쓰기 rename을 막는다(테스트 환경에서만 지나간다).
      if (await file.exists()) await file.delete();
      await temp.rename(file.path);
    }
  }

  Future<File> exportBackup(AppData data) async {
    final dir = await getApplicationDocumentsDirectory();
    final name =
        'anime-checker-backup-${DateTime.now().millisecondsSinceEpoch}.json';
    final file = File('${dir.path}${Platform.pathSeparator}$name');
    await file.writeAsString(
      data.copyWith(lastBackupAt: DateTime.now()).toPrettyJson(),
      flush: true,
    );
    return file;
  }

  /// 백업 JSON을 읽는다. 형식이 다르면 FormatException을 던진다.
  AppData parseBackup(String raw) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      throw const FormatException('JSON 형식이 아닙니다.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('백업 파일 형식이 아닙니다.');
    }
    // 애니 체크 백업이라면 최소한 이 항목들 중 하나는 들어 있다.
    const markers = ['animeList', 'watchedEpisodes', 'wishList'];
    if (!markers.any(decoded.containsKey)) {
      throw const FormatException('애니 체크 백업 파일이 아닙니다.');
    }
    try {
      return AppData.fromJson(decoded);
    } catch (_) {
      throw const FormatException('백업 내용을 읽을 수 없습니다.');
    }
  }
}
