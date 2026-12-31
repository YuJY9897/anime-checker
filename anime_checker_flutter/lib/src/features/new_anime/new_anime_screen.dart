import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_controller.dart';
import '../../core/format/date_text.dart';
import '../../data/models/models.dart';
import '../../widgets/anime_card.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/scroll_top_area.dart';
import '../detail/detail_screen.dart';

/// 새 화 목록의 정렬 기준. 보관함과 달리 아직 보관함에 없는 작품이라
/// 진행률이 없으므로, 방영일과 제목만 고른다.
enum NewAnimeSort { airDateAsc, airDateDesc, title }

extension NewAnimeSortText on NewAnimeSort {
  String get label {
    switch (this) {
      case NewAnimeSort.airDateAsc:
        return '방영일 빠른순';
      case NewAnimeSort.airDateDesc:
        return '방영일 늦은순';
      case NewAnimeSort.title:
        return '제목순';
    }
  }

  String get key {
    switch (this) {
      case NewAnimeSort.airDateAsc:
        return 'airDateAsc';
      case NewAnimeSort.airDateDesc:
        return 'airDateDesc';
      case NewAnimeSort.title:
        return 'title';
    }
  }

  static NewAnimeSort fromKey(String key) {
    for (final value in NewAnimeSort.values) {
      if (value.key == key) return value;
    }
    return NewAnimeSort.airDateAsc;
  }
}

class NewAnimeScreen extends ConsumerStatefulWidget {
  const NewAnimeScreen({super.key});

  @override
  ConsumerState<NewAnimeScreen> createState() => _NewAnimeScreenState();
}

class _NewAnimeScreenState extends ConsumerState<NewAnimeScreen> {
  int? selectedYear;
  int? selectedQuarter;
  String typeFilter = 'all';
  bool initializedFromSettings = false;

  int _quarterOf(int month) => ((month - 1) ~/ 3) + 1;

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(appControllerProvider).ensureNewAnimeLoaded(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final settings = controller.settings;
    final items = controller.newAnime;
    final sort = NewAnimeSortText.fromKey(settings.newAnimeSort);
    final years = _years(items);
    if (!initializedFromSettings) {
      final now = DateTime.now();
      selectedYear = now.year;
      selectedQuarter = _quarterOf(now.month);
      initializedFromSettings = true;
    }
    if (!years.contains(selectedYear)) selectedYear = years.firstOrNull;
    final filtered =
        items.where((anime) {
          final date = parseDate(anime.firstAirDate);
          if (date == null) return false;
          if (selectedYear != null && date.year != selectedYear) return false;
          if (selectedQuarter != null &&
              _quarterOf(date.month) != selectedQuarter) {
            return false;
          }
          if (typeFilter == 'movie' && !anime.isMovie) return false;
          if (typeFilter == 'tv' && anime.isMovie) return false;
          return true;
        }).toList()..sort((a, b) {
          switch (sort) {
            case NewAnimeSort.title:
              return a.title.compareTo(b.title);
            case NewAnimeSort.airDateAsc:
            case NewAnimeSort.airDateDesc:
              final da = parseDate(a.firstAirDate);
              final db = parseDate(b.firstAirDate);
              if (da == null || db == null) return 0;
              return sort == NewAnimeSort.airDateAsc
                  ? da.compareTo(db)
                  : db.compareTo(da);
          }
        });
    return ScrollTopArea(
      builder: (scrollController) => RefreshIndicator(
        onRefresh: () => controller.refreshNewAnime(),
        child: ListView(
          controller: scrollController,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      controller.newAnimeLoading
                          ? '불러오는 중…'
                          : controller.newAnimeBasis,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: '새로고침',
                    onPressed: controller.newAnimeLoading
                        ? null
                        : controller.refreshNewAnime,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
            ),
            if (years.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: selectedYear,
                        style: Theme.of(context).textTheme.bodyMedium,
                        decoration: const InputDecoration(
                          labelText: '연도',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: years
                            .map(
                              (year) => DropdownMenuItem(
                                value: year,
                                child: Text('$year년'),
                              ),
                            )
                            .toList(),
                        onChanged: (value) => setState(() {
                          selectedYear = value;
                        }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<int?>(
                        initialValue: selectedQuarter,
                        style: Theme.of(context).textTheme.bodyMedium,
                        decoration: const InputDecoration(
                          labelText: '분기',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem<int?>(
                            value: null,
                            child: Text('전체'),
                          ),
                          DropdownMenuItem<int?>(value: 1, child: Text('1분기')),
                          DropdownMenuItem<int?>(value: 2, child: Text('2분기')),
                          DropdownMenuItem<int?>(value: 3, child: Text('3분기')),
                          DropdownMenuItem<int?>(value: 4, child: Text('4분기')),
                        ],
                        onChanged: (value) => setState(() {
                          selectedQuarter = value;
                        }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: typeFilter,
                        style: Theme.of(context).textTheme.bodyMedium,
                        decoration: const InputDecoration(
                          labelText: '구분',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'all', child: Text('전체')),
                          DropdownMenuItem(value: 'tv', child: Text('애니')),
                          DropdownMenuItem(value: 'movie', child: Text('극장판')),
                        ],
                        onChanged: (value) => setState(() {
                          typeFilter = value ?? 'all';
                        }),
                      ),
                    ),
                  ],
                ),
              ),
            // 보관함과 같은 양식으로 둔다. 둘 다 목록 화면이라 세는 자리와
            // 정렬 자리가 다르면 화면을 옮길 때마다 다시 찾게 된다.
            if (items.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 8,
                  children: [
                    Text(
                      '총 ${filtered.length}개',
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
                        items: NewAnimeSort.values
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
                              settings.copyWith(newAnimeSort: value),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
            if (controller.newAnimeLoading && items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 60),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 14),
                      Text(
                        '신작 정보를 모으고 있어요. 조금만 기다려 주세요.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              )
            else if (items.isEmpty)
              EmptyState(
                title: '신작 정보를 가져오지 못했어요',
                // 예외 문자열은 화면에 붙이지 않는다.
                message: '지금 신작 정보를 못 가져왔어요. 잠시 뒤 다시 시도해 주세요.',
                actionLabel: '다시 시도',
                onAction: controller.refreshNewAnime,
              )
            else if (filtered.isEmpty)
              const EmptyState(
                title: '해당 분기의 작품이 없어요',
                message: '다른 분기를 선택하거나 새로고침해 주세요.',
              )
            else
              TwoColumnAnimeGrid(
                listMode: !controller.settings.showPosterImages,
                children: filtered.map((anime) {
                  final inLibrary = controller.isInLibrary(anime.id);
                  final wished = controller.isWished(anime.id);
                  return AnimePosterCard.fromAnime(
                    anime: anime,
                    showImage: settings.showPosterImages,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => DetailScreen.preview(anime: anime),
                      ),
                    ),
                    listMode: !controller.settings.showPosterImages,
                    // 카드와 상세가 같은 판정을 쓰게 한다.
                    statusLabel: controller.animeStatusLabel(anime),
                    metaLines: animeBroadcastMetaLines(
                      anime.firstAirDate,
                      status: anime.status,
                      isMovie: anime.isMovie,
                      withStatus: false,
                    ),
                    actions: [
                      AnimeCardAction(
                        label: inLibrary ? '추가됨' : '추가',
                        filled: !inLibrary,
                        onPressed: inLibrary
                            ? null
                            : () => controller.addAnime(anime),
                      ),
                      // 보관함에 넣으면 찜에서 빠진다. 보관함 작품에
                      // 찜을 눌러도 addWish가 막아 아무 일도 없으므로,
                      // 눌리는 버튼으로 두지 않는다.
                      AnimeCardAction(
                        label: wished ? '찜해제' : '찜',
                        onPressed: inLibrary
                            ? null
                            : () => controller.toggleWish(anime),
                      ),
                    ],
                    onLongPress: () => _showMenu(context, controller, anime),
                  );
                }).toList(),
              ),
          ],
        ),
      ),
    );
  }

  List<int> _years(List<Anime> items) {
    final now = DateTime.now();
    final years = {
      now.year,
      ...items.map((anime) => parseDate(anime.firstAirDate)?.year).nonNulls,
    }.toList()..sort((a, b) => b.compareTo(a));
    return years;
  }

  void _showMenu(BuildContext context, AppController controller, Anime anime) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.archive_outlined),
              title: Text(controller.isInLibrary(anime.id) ? '추가됨' : '추가'),
              onTap: controller.isInLibrary(anime.id)
                  ? null
                  : () {
                      Navigator.pop(context);
                      controller.addAnime(anime);
                    },
            ),
            ListTile(
              leading: Icon(
                controller.isWished(anime.id) ? Icons.star : Icons.star_border,
              ),
              title: Text(controller.isWished(anime.id) ? '찜해제' : '찜'),
              onTap: controller.isInLibrary(anime.id)
                  ? null
                  : () {
                      Navigator.pop(context);
                      controller.toggleWish(anime);
                    },
            ),
          ],
        ),
      ),
    );
  }
}
