import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/models.dart';
import '../../state/app_controller.dart';
import '../../state/series_query.dart';
import '../../core/format/date_text.dart';
import '../../widgets/anime_card.dart';
import '../../widgets/series_card.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/section_header.dart';
import '../detail/detail_screen.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  bool _searched = false;
  final textController = TextEditingController();

  @override
  void dispose() {
    textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    // 묶음은 한 칸이므로 세는 단위도 칸이어야 한다. 작품 수를 세면 머리글의
    // 개수와 아래에 보이는 카드 수가 어긋난다.
    final entries = controller.foldSearchResults(controller.searchResults);
    return Scaffold(
      appBar: AppBar(title: const Text('검색')),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: textController,
                    // 검색하러 들어온 화면이라 입력 칸을 한 번 더 누르게 할
                    // 이유가 없다. 바로 키보드가 올라온다.
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(hintText: '애니 제목 검색'),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _submit, child: const Text('검색')),
              ],
            ),
          ),
          // 아직 한 번도 검색하지 않았으면 '0개 / 결과가 없어요'를 띄우지 않는다.
          // 처음 들어온 사람에게 실패 화면처럼 보인다.
          if (!_searched)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text(
                controller.apiConfigured
                    ? '보고 싶은 애니 제목을 넣어 보세요.'
                    : 'API 주소가 연결되지 않아 지금은 보관함 안에서만 검색돼요.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else ...[
            SectionHeader(
              title: '검색 결과',
              meta: controller.apiConfigured
                  ? '${entries.length}개'
                  : '${entries.length}개 · 보관함 검색',
            ),
            if (controller.searchResults.isEmpty)
              EmptyState(
                title: controller.searchError == null
                    ? '검색 결과가 없어요'
                    : '검색하지 못했어요',
                message: controller.searchError ?? '다른 제목으로 찾아보세요.',
                icon: Icons.search,
              )
            else
              TwoColumnAnimeGrid(
                listMode: !controller.settings.showPosterImages,
                // 이미 묶어 둔 시리즈는 검색 결과에서도 한 칸으로 접는다.
                children: entries
                    .map(
                      (entry) => entry.isGroup
                          ? seriesCard(
                              context,
                              controller,
                              entry,
                              onTap: () => _showMembers(context, entry),
                              // 묶음 칸만 버튼이 없으면 옆 카드와 높이가 맞춰져
                              // 아래가 비고, 눌러서 펼친다는 것도 알 수 없다.
                              actions: _seriesActions(
                                context,
                                controller,
                                entry,
                              ),
                            )
                          : searchResultCard(context, controller, entry.anime!),
                    )
                    .toList(),
              ),
          ],
        ],
      ),
    );
  }

  /// 묶음 칸의 버튼. 시리즈는 한 편씩 고르기보다 통째로 넣는 쪽이 흔해서
  /// '전부 추가'를 주 버튼으로 둔다. 한 편만 넣고 싶으면 펼쳐서 고른다.
  List<AnimeCardAction> _seriesActions(
    BuildContext context,
    AppController controller,
    SeriesEntry entry,
  ) {
    final left = [
      for (final anime in entry.members)
        if (!controller.isInLibrary(anime.id)) anime,
    ];
    return [
      AnimeCardAction(
        label: left.isEmpty ? '추가됨' : '전부 추가',
        filled: left.isNotEmpty,
        onPressed: left.isEmpty ? null : () => _addSeries(context, entry),
      ),
      AnimeCardAction(
        label: '펼쳐 보기',
        onPressed: () => _showMembers(context, entry),
      ),
    ];
  }

  Future<void> _addSeries(BuildContext context, SeriesEntry entry) async {
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(appControllerProvider);
    // 넣기 전의 보관함 수를 재 둔다. 극장판이 몇 편 딸려 왔는지는 넣어 봐야
    // 알 수 있어서, 넣은 뒤와 견주는 것 말고는 셀 방법이 없다.
    final before = controller.libraryAnime.length;
    try {
      await controller.addSeries(entry.members);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('보관함에 넣지 못했어요. 기기 저장 공간을 확인해 주세요.')),
      );
      return;
    }
    final added = controller.libraryAnime.length - before;
    if (added <= 0) return;
    messenger.showSnackBar(
      SnackBar(content: Text('${entry.title} $added편을 보관함에 넣었어요.')),
    );
  }

  /// 묶음 칸을 누르면 안에 든 작품을 펼쳐 준다. 한 칸으로 접으면 보관함에
  /// 없는 작품의 추가·찜 버튼이 가려지므로, 여기서 작품마다 누르게 한다.
  void _showMembers(BuildContext context, SeriesEntry entry) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      // 높이를 안 막으면 7편짜리 묶음이 화면을 끝까지 덮어 전체 화면 전환처럼
      // 보이고, 드래그 핸들이 상태바와 겹친다.
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.72,
      ),
      builder: (_) => Consumer(
        builder: (context, ref, _) {
          final controller = ref.watch(appControllerProvider);
          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          entry.title,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      Text(
                        '${entry.members.length}편',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      for (final anime in entry.members)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: searchResultCard(
                            context,
                            controller,
                            anime,
                            listMode: true,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _submit() {
    setState(() => _searched = true);
    ref.read(appControllerProvider).search(textController.text);
  }
}

/// 검색 결과 한 칸. 격자와 묶음 시트가 같은 카드를 쓴다.
AnimePosterCard searchResultCard(
  BuildContext context,
  AppController controller,
  Anime anime, {
  bool? listMode,
}) {
  final inLibrary = controller.isInLibrary(anime.id);
  final wished = controller.isWished(anime.id);
  return AnimePosterCard.fromAnime(
    anime: anime,
    showImage: controller.settings.showPosterImages,
    listMode: listMode ?? !controller.settings.showPosterImages,
    seriesTitle: controller.groupOf(anime.id)?.title ?? '',
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => DetailScreen.preview(anime: anime)),
    ),
    statusLabel: animeAiringStatusLabel(
      anime.firstAirDate,
      status: anime.status,
    ),
    metaLines: [
      ...animeBroadcastMetaLines(
        anime.firstAirDate,
        status: anime.status,
        isMovie: anime.isMovie,
        withStatus: false,
      ),
    ],
    actions: [
      AnimeCardAction(
        label: inLibrary ? '추가됨' : '추가',
        filled: !inLibrary,
        onPressed: inLibrary ? null : () => controller.addAnime(anime),
      ),
      // 보관함에 넣으면 찜에서 빠진다. 보관함 작품에 찜을 눌러도 addWish가
      // 막아 아무 일도 없으므로, 눌리는 버튼으로 두지 않는다.
      AnimeCardAction(
        label: wished ? '찜해제' : '찜',
        onPressed: inLibrary ? null : () => controller.toggleWish(anime),
      ),
    ],
  );
}
