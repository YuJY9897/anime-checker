import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/models.dart';
import '../../state/app_controller.dart';
import '../../widgets/anime_card.dart';
import '../../widgets/progress_bar.dart';
import '../../widgets/section_header.dart';
import '../detail/detail_screen.dart';
import 'series_edit_screen.dart';

/// 묶은 시리즈 하나를 펼쳐 보여준다. 안에서 본편과 외전으로 나뉜다.
///
/// 작품은 저마다 보관함에 그대로 있고 시청 기록 좌표도 그대로다. 이 화면은
/// 흩어진 작품을 한자리에 모아 보여줄 뿐이다.
class SeriesDetailScreen extends ConsumerWidget {
  const SeriesDetailScreen({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(appControllerProvider);
    final group = controller.data.seriesGroups[groupId];
    if (group == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('시리즈')),
        body: const Center(child: Text('묶음을 찾을 수 없어요')),
      );
    }
    final main = controller.groupMainAnime(group);
    final side = controller.groupSideAnime(group);
    final progress = controller.groupProgress(group);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('시리즈'),
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: '묶음 편집',
            icon: const Icon(Icons.tune),
            onPressed: () {
              final first = main.firstOrNull ?? side.firstOrNull;
              if (first == null) return;
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SeriesEditScreen(animeId: first.id),
                ),
              );
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          _header(context, controller, group, main, side, progress),
          if (main.isNotEmpty) ...[
            const SectionHeader(title: '본편'),
            _grid(context, controller, main),
          ],
          if (side.isNotEmpty) ...[
            const SectionHeader(title: '외전'),
            _grid(context, controller, side),
          ],
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  /// 묶음 전체를 한눈에. 안에 든 작품 수와 합산 진행률을 보여준다.
  Widget _header(
    BuildContext context,
    AppController controller,
    SeriesGroup group,
    List<Anime> main,
    List<Anime> side,
    ({int watched, int total}) progress,
  ) {
    final colors = Theme.of(context).colorScheme;
    final poster = group.posterUrl.trim().isNotEmpty
        ? group.posterUrl
        : (main.firstOrNull ?? side.firstOrNull)?.posterUrl ?? '';
    final hasPoster = poster.trim().isNotEmpty;
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final ratio = progress.total == 0 ? 0.0 : progress.watched / progress.total;

    // 높이를 못으로 박으면 제목이 두 줄이거나 글씨 크기를 키운 기기에서
    // 내용이 넘쳐 잘린다. 최소 높이만 주고 내용이 길면 늘어나게 둔다.
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: topInset + 196),
      // BackdropFilter는 제 경계를 안 지키고 밖까지 번진다.
      child: ClipRect(
        child: Stack(
          // 자리를 잡지 않은 자식(아래 Padding)이 높이를 정하고, 배경은
          // 그 높이에 맞춰 깔린다. 내용은 아래쪽에 붙인다.
          alignment: Alignment.bottomLeft,
          children: [
            if (hasPoster)
              Positioned.fill(
                child: Image.network(
                  poster,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) =>
                      const SizedBox.shrink(),
                ),
              ),
            if (hasPoster)
              Positioned.fill(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                  child: const ColoredBox(color: Color(0x66000000)),
                ),
              ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      colors.surface.withValues(alpha: 0.45),
                      colors.surface.withValues(alpha: 0.82),
                      colors.surface,
                    ],
                    stops: const [0, 0.62, 1],
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, topInset + 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '시리즈',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    group.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(
                      context,
                    ).textTheme.headlineSmall?.copyWith(height: 1.14),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    [
                      if (main.isNotEmpty) '본편 ${main.length}편',
                      if (side.isNotEmpty) '외전 ${side.length}편',
                    ].join(' · '),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (progress.total > 0) ...[
                    const SizedBox(height: 10),
                    GradientProgressBar(value: ratio, height: 5),
                    const SizedBox(height: 7),
                    Text(
                      '${progress.watched}/${progress.total}화 · '
                      '${(ratio * 100).round()}%',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _grid(
    BuildContext context,
    AppController controller,
    List<Anime> items,
  ) {
    final listMode = !controller.settings.showPosterImages;
    return TwoColumnAnimeGrid(
      listMode: listMode,
      children: [
        for (final anime in items)
          AnimePosterCard.fromAnime(
            anime: anime,
            showImage: controller.settings.showPosterImages,
            listMode: listMode,
            progress: controller.progressRatio(anime),
            statusLabel: controller.animeStatusLabel(anime),
            metaLines: [
              controller.progressLabel(anime),
              // 한 화도 안 봤으면 '0/10화 · 0%'가 이미 그 말이다.
              if (controller.progressRatio(anime) > 0)
                controller.latestWatchLabel(anime),
            ],
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => DetailScreen(animeId: anime.id),
              ),
            ),
          ),
      ],
    );
  }
}
