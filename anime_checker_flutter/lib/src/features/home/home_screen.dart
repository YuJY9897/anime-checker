import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_controller.dart';
import '../../core/format/date_text.dart';
import '../../data/models/models.dart';
import '../../widgets/anime_card.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/scroll_top_area.dart';
import '../../widgets/section_header.dart';
import '../detail/detail_screen.dart';

/// 새 화 목록의 정렬 기준. 이어볼 화가 있는 보관함 작품만 오는 자리라
/// 방영일과 진행률을 함께 고른다.
enum NewEpisodeSort { recentEpisode, oldestEpisode, lowProgress, title }

extension NewEpisodeSortText on NewEpisodeSort {
  String get label {
    switch (this) {
      case NewEpisodeSort.recentEpisode:
        return '새 화 최신순';
      case NewEpisodeSort.oldestEpisode:
        return '새 화 오래된순';
      case NewEpisodeSort.lowProgress:
        return '진행 낮은순';
      case NewEpisodeSort.title:
        return '제목순';
    }
  }

  String get key {
    switch (this) {
      case NewEpisodeSort.recentEpisode:
        return 'recentEpisode';
      case NewEpisodeSort.oldestEpisode:
        return 'oldestEpisode';
      case NewEpisodeSort.lowProgress:
        return 'lowProgress';
      case NewEpisodeSort.title:
        return 'title';
    }
  }

  static NewEpisodeSort fromKey(String key) {
    for (final value in NewEpisodeSort.values) {
      if (value.key == key) return value;
    }
    return NewEpisodeSort.recentEpisode;
  }
}

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(appControllerProvider);
    final sort = NewEpisodeSortText.fromKey(controller.settings.newEpisodeSort);
    final targets = sortNewEpisodes(controller.todayTargets, sort, controller);
    return ScrollTopArea(
      builder: (scrollController) => RefreshIndicator(
        onRefresh: () async {
          await controller.load();
          await controller.syncAiringEpisodes(force: true);
        },
        child: ListView(
          controller: scrollController,
          children: [
            SectionHeader(title: '이어볼 애니', meta: nowBasisText()),
            // 보관함과 같은 양식으로 둔다.
            if (targets.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 8,
                  children: [
                    Text(
                      '총 ${targets.length}개',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    SizedBox(
                      width:
                          172 *
                          MediaQuery.textScalerOf(
                            context,
                          ).scale(1).clamp(1.0, 1.4),
                      child: DropdownButtonFormField<String>(
                        initialValue: sort.key,
                        style: Theme.of(context).textTheme.bodyMedium,
                        decoration: const InputDecoration(
                          labelText: '정렬',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: NewEpisodeSort.values
                            .map(
                              (value) => DropdownMenuItem(
                                value: value.key,
                                child: Text(value.label),
                              ),
                            )
                            .toList(),
                        onChanged: (value) {
                          if (value != null) {
                            controller.updateSettings(
                              controller.settings.copyWith(
                                newEpisodeSort: value,
                              ),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
            if (targets.isEmpty)
              const EmptyState(
                title: '이어볼 작품이 없어요',
                message: '보관함에 추가한 작품 중 아직 안 본 화가 있으면 여기에 보여요.',
              )
            else
              TwoColumnAnimeGrid(
                listMode: !controller.settings.showPosterImages,
                children: [
                  for (final target in targets)
                    AnimePosterCard.fromAnime(
                      anime: target.anime,
                      showImage: controller.settings.showPosterImages,
                      listMode: !controller.settings.showPosterImages,
                      onTap: () => _open(context, target.anime.id),
                      seriesTitle:
                          controller.groupOf(target.anime.id)?.title ?? '',
                      metaLines: _metaLines(target, controller),
                      onLongPress: () =>
                          _showAnimeMenu(context, controller, target),
                    ),
                ],
              ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  /// 새 화는 묶음으로 접지 않는다. '이어볼 화'가 작품마다 달라서 한 칸으로
  /// 접으면 어느 화를 가리키는지 알 수 없다. 소속은 카드의 시리즈 줄에 적는다.
  List<String> _metaLines(EpisodeTarget target, AppController controller) => [
    '이어볼 화: '
        '${seasonDisplayName(target.season.number, target.season.name)} '
        '${episodeLabel(target.episode)}',
    '방영일: ${formatStoredDate(target.episode.airDate)}',
  ];

  void _open(BuildContext context, String animeId) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => DetailScreen(animeId: animeId)));
  }

  void _showAnimeMenu(
    BuildContext context,
    AppController controller,
    EpisodeTarget target,
  ) {
    final animeId = target.anime.id;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.check_circle_outline),
              title: Text('${episodeLabel(target.episode)} 시청 완료'),
              onTap: () {
                Navigator.pop(context);
                controller.setEpisodeWatched(
                  target.anime,
                  target.season,
                  target.episode,
                  true,
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.pause_circle_outline),
              title: Text(controller.isDropped(animeId) ? '복귀' : '보류'),
              onTap: () {
                Navigator.pop(context);
                controller.toggleDropped(animeId);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('삭제'),
              onTap: () {
                Navigator.pop(context);
                _confirmDelete(context, controller, target.anime);
              },
            ),
          ],
        ),
      ),
    );
  }

  /// 보관함·상세와 같은 확인을 거쳐야 시청 기록이 지워진다.
  void _confirmDelete(
    BuildContext context,
    AppController controller,
    Anime anime,
  ) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('삭제할까요?'),
        content: Text('${anime.title} 기록을 삭제합니다.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              controller.deleteAnime(anime.id);
            },
            child: const Text('삭제'),
          ),
        ],
      ),
    );
  }
}

/// 고른 기준으로 다시 늘어놓는다. todayTargets가 이미 새 화 최신순으로
/// 주므로, 그 기준이면 그대로 쓴다.
List<EpisodeTarget> sortNewEpisodes(
  List<EpisodeTarget> targets,
  NewEpisodeSort sort,
  AppController controller,
) {
  if (sort == NewEpisodeSort.recentEpisode) return targets;
  final sorted = [...targets];
  switch (sort) {
    case NewEpisodeSort.recentEpisode:
      break;
    case NewEpisodeSort.oldestEpisode:
      // 최신순으로 온 것을 뒤집으면 날짜를 모르는 작품까지 함께 뒤집혀
      // 맨 위로 올라온다. 날짜가 있는 것끼리만 견준다.
      sorted.sort((a, b) {
        final da = parseDate(a.episode.airDate);
        final db = parseDate(b.episode.airDate);
        if (da == null && db == null) {
          return a.anime.title.compareTo(b.anime.title);
        }
        if (da == null) return 1;
        if (db == null) return -1;
        final compared = da.compareTo(db);
        return compared != 0
            ? compared
            : a.anime.title.compareTo(b.anime.title);
      });
    case NewEpisodeSort.lowProgress:
      sorted.sort((a, b) {
        final compared = controller
            .progressRatio(a.anime)
            .compareTo(controller.progressRatio(b.anime));
        return compared != 0
            ? compared
            : a.anime.title.compareTo(b.anime.title);
      });
    case NewEpisodeSort.title:
      sorted.sort((a, b) => a.anime.title.compareTo(b.anime.title));
  }
  return sorted;
}
