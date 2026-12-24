import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_controller.dart';
import '../../state/series_query.dart';
import '../../core/format/date_text.dart';
import '../../core/format/genre_text.dart';
import '../../data/models/models.dart';
import '../../widgets/anime_card.dart';
import '../../widgets/series_card.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/scroll_top_area.dart';
import '../detail/detail_screen.dart';
import '../series/series_detail_screen.dart';

enum LibraryMode { library, dropped }

enum LibrarySort {
  title,
  recentAirDate,
  lowProgress,
  highProgress,
  completedFirst,
}

extension LibrarySortText on LibrarySort {
  String get label {
    switch (this) {
      case LibrarySort.title:
        return '제목순';
      case LibrarySort.recentAirDate:
        return '최근 방영일순';
      case LibrarySort.lowProgress:
        return '진행 낮은순';
      case LibrarySort.highProgress:
        return '진행 높은순';
      case LibrarySort.completedFirst:
        return '완료 먼저';
    }
  }

  String get key {
    switch (this) {
      case LibrarySort.title:
        return 'title';
      case LibrarySort.recentAirDate:
        return 'recentAirDate';
      case LibrarySort.lowProgress:
        return 'lowProgress';
      case LibrarySort.highProgress:
        return 'highProgress';
      case LibrarySort.completedFirst:
        return 'completedFirst';
    }
  }

  static LibrarySort fromKey(String key) {
    for (final value in LibrarySort.values) {
      if (value.key == key) return value;
    }
    return LibrarySort.title;
  }
}

/// 제목으로 짐작해 모아 둔 칸을 묶음으로 저장하고 시리즈 화면을 연다.
///
/// 멤버 가운데 이미 저장된 묶음에 든 작품이 있으면 그 묶음에 이어 넣는다.
/// 새로 만들면 사용자가 붙인 이름과 본편·외전 구분이 사라진다.
Future<void> _openGuessedSeries(
  BuildContext context,
  AppController controller,
  SeriesEntry entry,
) async {
  String? existing;
  for (final anime in entry.members) {
    final group = controller.groupOf(anime.id);
    if (group != null) {
      existing = group.id;
      break;
    }
  }
  final id = await controller.linkSeriesAll(
    animeIds: [for (final anime in entry.members) anime.id],
    title: entry.title,
    groupId: existing,
  );
  if (!context.mounted || id.isEmpty) return;
  await Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => SeriesDetailScreen(groupId: id)));
}

class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key, required this.mode});

  final LibraryMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(appControllerProvider);
    final sort = LibrarySortText.fromKey(controller.settings.librarySort);
    final items = mode == LibraryMode.library
        ? controller.libraryAnime
        : controller.droppedAnime;
    // 묶음은 한 칸이므로 세는 단위도, 정렬하는 단위도 칸이어야 한다.
    // 작품으로 정렬하고 나서 접으면 묶음이 첫 멤버 자리에 끼어, 진행률
    // 50%인 묶음이 95% 카드 위에 오고 가나다순도 어긋난다.
    final entries = _sortedEntries(
      controller.foldIntoSeries(items),
      controller,
    );
    return ScrollTopArea(
      builder: (scrollController) => ListView(
        controller: scrollController,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            // 글자를 키우면 둘이 한 줄에 안 들어간다. Row면 정렬 칸이
            // 잘리므로, 못 들어갈 때 아래로 쌓이게 둔다.
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 8,
              children: [
                Text(
                  '총 ${entries.length}개',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                SizedBox(
                  // 172를 못으로 박아 두면 키운 글자가 칸을 넘는다.
                  // 배율만큼 넓히되 끝없이 넓어지지는 않게 막는다.
                  width:
                      172 *
                      MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.4),
                  child: DropdownButtonFormField<String>(
                    initialValue: sort.key,
                    decoration: const InputDecoration(
                      labelText: '정렬',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: LibrarySort.values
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
                          controller.settings.copyWith(librarySort: value),
                        );
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
          if (items.isEmpty)
            EmptyState(
              title: mode == LibraryMode.library
                  ? '보관함이 비어 있어요'
                  : '보류한 작품이 없어요',
              message: mode == LibraryMode.library
                  ? '검색이나 신작 애니에서 작품을 추가해 보세요.'
                  : '잠깐 멈춘 작품은 여기에서 따로 관리돼요.',
            )
          else
            TwoColumnAnimeGrid(
              listMode: !controller.settings.showPosterImages,
              // 묶은 시리즈는 한 칸으로 접는다. 작품은 보관함에 그대로 있고
              // 접는 것은 보여줄 때뿐이다.
              children: entries.map((entry) {
                if (entry.isGroup) {
                  return seriesCard(
                    context,
                    controller,
                    entry,
                    // 저장된 묶음은 그대로 시리즈 화면으로 간다. 제목으로
                    // 짐작해 모아 둔 칸은 저장된 묶음이 없으므로, 누른
                    // 그때 묶음으로 저장하고 같은 화면을 연다.
                    onTap: entry.group != null
                        ? null
                        : () => _openGuessedSeries(context, controller, entry),
                    actions: [
                      AnimeCardAction(
                        label: mode == LibraryMode.library ? '보류' : '복귀',
                        onPressed: () {
                          for (final anime in entry.members) {
                            controller.toggleDropped(anime.id);
                          }
                        },
                      ),
                    ],
                  );
                }
                final anime = entry.anime!;
                final reason = controller.droppedReason(anime.id);
                final metaLines = [
                  if (anime.isMovie) '극장판',
                  // 편성표와 같은 판정을 쓴다. 상태만 보면 이미 끝난 작품도
                  // '금요일'이라고 적혀 편성표에 없는 것과 어긋난다.
                  if (mode == LibraryMode.library &&
                      !anime.isMovie &&
                      controller.isOnAirThisWeek(anime) &&
                      hasUsefulText(anime.weekday))
                    anime.weekday,
                  if (mode == LibraryMode.dropped && reason.isNotEmpty) reason,
                  controller.progressLabel(anime),
                  // 한 화도 안 봤으면 '0/10화 · 0%'가 이미 그 말이다.
                  // '아직 시청 기록 없음'까지 붙으면 같은 말을 두 번 한다.
                  if (controller.progressRatio(anime) > 0)
                    controller.latestWatchLabel(anime),
                ];
                return AnimePosterCard.fromAnime(
                  anime: anime,
                  showImage: controller.settings.showPosterImages,
                  listMode: !controller.settings.showPosterImages,
                  // 묶음 카드와 같은 말로 적는다. 묶음만 '완결'을 달고
                  // 단일은 아무것도 없으면 같은 격자에서 따로 논다.
                  statusLabel: controller.animeStatusLabel(anime),
                  progress: controller.progressRatio(anime),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DetailScreen(animeId: anime.id),
                    ),
                  ),
                  metaLines: metaLines,
                  actions: [
                    AnimeCardAction(
                      label: mode == LibraryMode.library ? '보류' : '복귀',
                      onPressed: () => controller.toggleDropped(anime.id),
                    ),
                    AnimeCardAction(
                      label: '삭제',
                      onPressed: () =>
                          _confirmDelete(context, controller, anime),
                    ),
                  ],
                  onLongPress: () => _showMenu(context, controller, anime),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  /// 보여줄 칸을 정렬한다. 묶음 한 칸은 안에 든 작품을 합쳐서 본다.
  List<SeriesEntry> _sortedEntries(
    List<SeriesEntry> entries,
    AppController controller,
  ) {
    double ratioOf(SeriesEntry entry) {
      final progress = controller.animeProgress(entry.animeList);
      return progress.total == 0 ? 0 : progress.watched / progress.total;
    }

    DateTime airOf(SeriesEntry entry) => entry.animeList
        .map(_latestAirDate)
        .reduce((a, b) => a.isAfter(b) ? a : b);

    final sorted = [...entries];
    switch (LibrarySortText.fromKey(controller.settings.librarySort)) {
      case LibrarySort.title:
        sorted.sort((a, b) => a.title.compareTo(b.title));
      case LibrarySort.recentAirDate:
        sorted.sort((a, b) => airOf(b).compareTo(airOf(a)));
      case LibrarySort.lowProgress:
        sorted.sort((a, b) => ratioOf(a).compareTo(ratioOf(b)));
      case LibrarySort.highProgress:
        sorted.sort((a, b) => ratioOf(b).compareTo(ratioOf(a)));
      case LibrarySort.completedFirst:
        sorted.sort((a, b) {
          final aDone = ratioOf(a) >= 1;
          final bDone = ratioOf(b) >= 1;
          if (aDone != bDone) return aDone ? -1 : 1;
          return a.title.compareTo(b.title);
        });
    }
    return sorted;
  }

  DateTime _latestAirDate(Anime anime) {
    DateTime latest = DateTime(0);
    for (final season in anime.seasons) {
      for (final episode in season.episodes) {
        final date = parseDate(episode.airDate);
        if (date != null && date.isAfter(latest)) latest = date;
      }
    }
    final firstAirDate = parseDate(anime.firstAirDate);
    if (firstAirDate != null && firstAirDate.isAfter(latest)) {
      latest = firstAirDate;
    }
    return latest;
  }

  void _showMenu(BuildContext context, AppController controller, Anime anime) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: Icon(
                controller.isDropped(anime.id)
                    ? Icons.play_circle_outline
                    : Icons.pause_circle_outline,
              ),
              title: Text(controller.isDropped(anime.id) ? '복귀' : '보류'),
              onTap: () {
                Navigator.pop(context);
                controller.toggleDropped(anime.id);
              },
            ),
            if (controller.isDropped(anime.id))
              ListTile(
                leading: const Icon(Icons.label_outline),
                title: const Text('보류 사유'),
                subtitle: Text(
                  controller.droppedReason(anime.id).isEmpty
                      ? '사유 없음'
                      : controller.droppedReason(anime.id),
                ),
                onTap: () {
                  Navigator.pop(context);
                  _editDroppedReason(context, controller, anime);
                },
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('삭제'),
              onTap: () {
                Navigator.pop(context);
                _confirmDelete(context, controller, anime);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDelete(
    BuildContext context,
    AppController controller,
    Anime anime,
  ) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('삭제할까요?'),
        content: Text('${anime.title} 기록을 보관함에서 삭제합니다.'),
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

  void _editDroppedReason(
    BuildContext context,
    AppController controller,
    Anime anime,
  ) {
    final textController = TextEditingController(
      text: controller.droppedReason(anime.id),
    );
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('보류 사유'),
        content: TextField(
          controller: textController,
          autofocus: true,
          decoration: const InputDecoration(hintText: '예: 나중에, 자막 대기'),
          maxLength: 30,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              controller.setDroppedReason(anime.id, textController.text);
            },
            child: const Text('저장'),
          ),
        ],
      ),
    );
  }
}
