import 'package:flutter/material.dart';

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
}) {
  final group = entry.group!;
  // 카드에 적는 숫자는 모두 지금 이 목록에 보이는 멤버만 센다. 묶음 전체로
  // 세면 보류된 멤버가 빠진 보관함 카드가 '시리즈 2 / 본편 3편'처럼
  // 배지와 어긋난다.
  final progress = controller.animeProgress(entry.members);
  final ratio = progress.total == 0 ? null : progress.watched / progress.total;
  final main = entry.members
      .where((anime) => group.mainIds.contains(anime.id))
      .toList();
  final side = entry.members
      .where((anime) => group.sideIds.contains(anime.id))
      .toList();

  return AnimePosterCard(
    title: group.title,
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
      if (progress.total > 0)
        '${progress.watched}/${progress.total}화'
            ' · ${((ratio ?? 0) * 100).round()}%',
    ],
    actions: actions,
    onLongPress: onLongPress,
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SeriesDetailScreen(groupId: group.id)),
    ),
  );
}
