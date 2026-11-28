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
  final progress = controller.groupProgress(group);
  final ratio = progress.total == 0 ? null : progress.watched / progress.total;
  final main = controller.groupMainAnime(group);
  final side = controller.groupSideAnime(group);
  // 묶음 안에 지금 방영 중인 작품이 있으면 그것을 묶음의 상태로 쓴다.
  final airing = entry.members.any(controller.isOnAirThisWeek);

  return AnimePosterCard(
    title: group.title,
    posterUrl: entry.posterUrl,
    genres: entry.members.expand((anime) => anime.genres).toSet().toList(),
    showImage: controller.settings.showPosterImages,
    listMode: !controller.settings.showPosterImages,
    statusLabel: airing ? '방영중' : '',
    badge: '시리즈 ${entry.members.length}',
    progress: ratio,
    metaLines: [
      [
        if (main.isNotEmpty) '본편 ${main.length}편',
        if (side.isNotEmpty) '외전 ${side.length}편',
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
