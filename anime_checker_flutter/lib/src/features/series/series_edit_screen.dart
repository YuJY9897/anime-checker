import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/models.dart';
import '../../state/app_controller.dart';

/// 한 작품을 기준으로 시리즈를 묶고 푸는 화면.
///
/// TMDB에는 시리즈를 잇는 정보가 없다. /tv 응답에 그런 필드가 없고
/// recommendations·similar·keywords 어디에도 진격! 거인중학교가 진격의 거인과
/// 함께 나오지 않는다. 제목 앞부분이 같은 것만 추천으로 올리고, 나머지는
/// 보관함 전체에서 직접 고른다.
class SeriesEditScreen extends ConsumerStatefulWidget {
  const SeriesEditScreen({super.key, required this.animeId});

  final String animeId;

  @override
  ConsumerState<SeriesEditScreen> createState() => _SeriesEditScreenState();
}

class _SeriesEditScreenState extends ConsumerState<SeriesEditScreen> {
  final searchController = TextEditingController();
  String keyword = '';

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final anime = controller.data.animeList[widget.animeId];
    if (anime == null) {
      return const Scaffold(body: Center(child: Text('작품을 찾을 수 없어요')));
    }
    final group = controller.groupOf(anime.id);
    final mates = controller.suggestSeriesMates(anime);
    final inGroup = group?.allIds.toSet() ?? <String>{};
    final others = controller.allAnime
        .where((item) => item.id != anime.id && !inGroup.contains(item.id))
        .where(
          (item) =>
              keyword.isEmpty ||
              item.title.toLowerCase().contains(keyword.toLowerCase()),
        )
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(group == null ? '시리즈로 묶기' : '시리즈 편집'),
        actions: [
          if (group != null)
            TextButton(
              onPressed: () => _rename(context, controller, group),
              child: const Text('이름'),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(
            group == null
                ? '같은 시리즈인 작품을 골라 한 묶음으로 만듭니다. 묶어도 작품과 시청 기록은 그대로 남습니다.'
                : '묶음에 넣거나 뺄 수 있습니다. 작품과 시청 기록은 그대로 남습니다.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (group != null) ...[
            const SizedBox(height: 16),
            _groupBox(context, controller, group),
          ],
          if (group == null && mates.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              '제목이 비슷해요',
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            for (final mate in mates)
              _addRow(context, controller, anime, mate, suggested: true),
          ],
          const SizedBox(height: 18),
          Text(
            '보관함에서 고르기',
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: searchController,
            decoration: const InputDecoration(hintText: '작품 이름'),
            onChanged: (value) => setState(() => keyword = value),
          ),
          const SizedBox(height: 8),
          if (others.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(
                '넣을 수 있는 작품이 없어요',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            )
          else
            for (final item in others.take(30))
              _addRow(context, controller, anime, item, suggested: false),
        ],
      ),
    );
  }

  Widget _groupBox(
    BuildContext context,
    AppController controller,
    SeriesGroup group,
  ) {
    final main = controller.groupMainAnime(group);
    final side = controller.groupSideAnime(group);
    Widget tile(Anime item, {required bool isSide}) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(isSide ? '외전' : '본편'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
            onPressed: () => controller.moveInSeries(
              animeId: item.id,
              groupId: group.id,
              asSide: !isSide,
            ),
            child: Text(isSide ? '본편으로' : '외전으로'),
          ),
          IconButton(
            tooltip: '묶음에서 빼기',
            icon: const Icon(Icons.close),
            onPressed: () => controller.removeFromSeries(item.id),
          ),
        ],
      ),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              group.title,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            for (final item in main) tile(item, isSide: false),
            for (final item in side) tile(item, isSide: true),
          ],
        ),
      ),
    );
  }

  Widget _addRow(
    BuildContext context,
    AppController controller,
    Anime anime,
    Anime target, {
    required bool suggested,
  }) {
    Future<void> add({required bool asSide}) async {
      final group = controller.groupOf(anime.id);
      await controller.linkSeries(
        anchorId: anime.id,
        otherId: target.id,
        otherIsSide: asSide,
        groupId: group?.id,
        newTitle: group == null
            ? _sharedTitle(anime.title, target.title)
            : null,
      );
    }

    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(target.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
            onPressed: () => add(asSide: false),
            child: const Text('본편'),
          ),
          TextButton(
            onPressed: () => add(asSide: true),
            child: const Text('외전'),
          ),
        ],
      ),
    );
  }

  /// 두 제목에서 공통으로 앞에 오는 부분을 시리즈 이름으로 쓴다.
  /// '페이트/제로'와 '페이트/스테이 나이트' -> '페이트'.
  String _sharedTitle(String a, String b) {
    final limit = a.length < b.length ? a.length : b.length;
    var cut = 0;
    while (cut < limit && a[cut] == b[cut]) {
      cut += 1;
    }
    final shared = a.substring(0, cut).trim();
    final cleaned = shared.replaceAll(RegExp(r'[\s/:：\-]+$'), '').trim();
    return cleaned.length >= 2 ? '$cleaned 시리즈' : a;
  }

  Future<void> _rename(
    BuildContext context,
    AppController controller,
    SeriesGroup group,
  ) async {
    final field = TextEditingController(text: group.title);
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('시리즈 이름'),
        content: TextField(controller: field, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, field.text),
            child: const Text('저장'),
          ),
        ],
      ),
    );
    if (next != null) await controller.renameSeries(group.id, next);
  }
}
