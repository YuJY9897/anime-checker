import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_controller.dart';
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
    final entries = controller.foldIntoSeries(controller.searchResults);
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
                    .map((entry) {
                      if (entry.isGroup) {
                        return seriesCard(context, controller, entry);
                      }
                      final anime = entry.anime!;
                      final inLibrary = controller.isInLibrary(anime.id);
                      final wished = controller.isWished(anime.id);
                      return AnimePosterCard.fromAnime(
                        anime: anime,
                        showImage: controller.settings.showPosterImages,
                        listMode: !controller.settings.showPosterImages,
                        seriesTitle:
                            controller.groupOf(anime.id)?.title ?? '',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => DetailScreen.preview(anime: anime),
                          ),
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
                      );
                    })
                    .toList(),
              ),
          ],
        ],
      ),
    );
  }

  void _submit() {
    setState(() => _searched = true);
    ref.read(appControllerProvider).search(textController.text);
  }
}
