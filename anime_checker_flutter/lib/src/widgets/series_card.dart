import 'package:flutter/material.dart';

import '../data/models/models.dart';
import '../features/series/series_detail_screen.dart';
import '../state/app_controller.dart';
import '../state/series_query.dart';
import 'anime_card.dart';

/// 묶인 시리즈를 목록에서 한 칸으로 그린다.
///
/// 목록 화면이 저마다 다르게 그리면 같은 묶음이 화면마다 달라 보인다.
/// 카드 모양을 한 군데서 만든다.
AnimePosterCard seriesCard(
  BuildContext context,
  AppController controller,
  SeriesEntry entry, {
  List<AnimeCardAction> actions = const [],
  VoidCallback? onLongPress,
  VoidCallback? onTap,
}) {
  // 검색에서 제목만 보고 짐작한 묶음은 저장된 그룹이 없다. 본편·외전 구분도
  // 없으므로 들어 있는 순서 그대로 적는다.
  final group = entry.group;
  assert(
    group != null || onTap != null,
    '짐작한 묶음은 저장된 그룹이 없으므로 누를 곳을 직접 정해야 한다',
  );
  // 카드에 적는 숫자는 모두 지금 이 목록에 보이는 멤버만 센다. 묶음 전체로
  // 세면 보류된 멤버가 빠진 보관함 카드가 '시리즈 2 / 본편 3편'처럼
  // 배지와 어긋난다.
  // 검색 묶음에는 보관함에 없는 작품이 섞인다. 그런 작품은 회차 정보가 없어
  // 분모에 안 잡히므로, 그대로 세면 한 편만 다 본 '시리즈 7' 칸이 100%가 된다.
  // 멤버가 전부 보관함에 있을 때만 진행률을 적는다.
  final tracked = entry.members
      .where((anime) => controller.isInLibrary(anime.id))
      .toList();
  final progress = controller.animeProgress(tracked);
  final ratio = progress.total == 0 || tracked.length != entry.members.length
      ? null
      : progress.watched / progress.total;
  final main = group == null
      ? entry.members
      : entry.members
            .where((anime) => group.mainIds.contains(anime.id))
            .toList();
  final side = group == null
      ? const <Anime>[]
      : entry.members
            .where((anime) => group.sideIds.contains(anime.id))
            .toList();

  return AnimePosterCard(
    title: entry.title,
    posterUrl: entry.posterUrl,
    genres: entry.members.expand((anime) => anime.genres).toSet().toList(),
    showImage: controller.settings.showPosterImages,
    listMode: !controller.settings.showPosterImages,
    statusLabel: controller.groupStatusLabel(entry.members),
    badge: '시리즈 ${entry.members.length}',
    progress: ratio,
    metaLines: [
      // 편 수만 적으면 검색에서 찾던 제목이 묶음 이름에 가려 안 보인다.
      // 안에 든 작품 제목을 적어 어떤 묶음인지 바로 알게 한다.
      [
        for (final anime in main) anime.title,
        for (final anime in side) anime.title,
      ].join(' · '),
      if (ratio != null)
        '${progress.watched}/${progress.total}화'
            ' · ${(ratio * 100).round()}%',
    ],
    actions: actions,
    onLongPress: onLongPress,
    onTap:
        onTap ??
        () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SeriesDetailScreen(groupId: group!.id),
          ),
        ),
  );
}
