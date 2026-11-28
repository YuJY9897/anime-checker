/// 여러 작품을 한 시리즈로 묶는다.
///
/// 검색하면 페이트/제로, 페이트/스테이 나이트, 무한의 검제가 TMDB에서 서로
/// 다른 작품으로 나온다. 보는 사람에게는 하나의 시리즈다. 진격의 거인과
/// 진격! 거인중학교처럼 본편과 외전이 갈라져 있는 경우도 같다.
///
/// 묶어도 작품 자체는 animeList에 그대로 둔다. 시청 기록 좌표
/// ({작품id}:s{시즌}:e{화})가 한 글자도 바뀌지 않으므로, 묶고 풀어도
/// 기록이 사라지지 않는다. 그룹은 보여주는 방식만 바꾼다.
///
/// TMDB에는 시리즈를 잇는 정보가 없다. /tv 응답에 그런 필드가 없고
/// recommendations·similar·keywords 어디에도 진격! 거인중학교가 진격의 거인과
/// 함께 나오지 않는다. 그래서 묶는 것은 사람이 정한다.
class SeriesGroup {
  const SeriesGroup({
    required this.id,
    required this.title,
    this.posterUrl = '',
    this.mainIds = const [],
    this.sideIds = const [],
  });

  final String id;
  final String title;

  /// 그룹 카드에 쓸 표지. 비어 있으면 본편 첫 작품의 표지를 쓴다.
  final String posterUrl;

  /// 본편. 넣은 순서가 보여주는 순서다.
  final List<String> mainIds;

  /// 외전·스핀오프.
  final List<String> sideIds;

  List<String> get allIds => [...mainIds, ...sideIds];

  bool contains(String animeId) =>
      mainIds.contains(animeId) || sideIds.contains(animeId);

  SeriesGroup copyWith({
    String? title,
    String? posterUrl,
    List<String>? mainIds,
    List<String>? sideIds,
  }) => SeriesGroup(
    id: id,
    title: title ?? this.title,
    posterUrl: posterUrl ?? this.posterUrl,
    mainIds: mainIds ?? this.mainIds,
    sideIds: sideIds ?? this.sideIds,
  );

  /// id만 바꾼 그룹. 저장본의 맵 키와 어긋난 id를 맞출 때만 쓴다.
  SeriesGroup withId(String next) => SeriesGroup(
    id: next,
    title: title,
    posterUrl: posterUrl,
    mainIds: mainIds,
    sideIds: sideIds,
  );

  /// 작품을 뺀 그룹. 본편과 외전 어느 쪽에 있든 빠진다.
  SeriesGroup without(String animeId) => copyWith(
    mainIds: mainIds.where((id) => id != animeId).toList(),
    sideIds: sideIds.where((id) => id != animeId).toList(),
  );

  /// 작품을 넣은 그룹. 이미 들어 있으면 그 자리에서 옮긴다.
  SeriesGroup with_(String animeId, {required bool asSide}) {
    final cleaned = without(animeId);
    return asSide
        ? cleaned.copyWith(sideIds: [...cleaned.sideIds, animeId])
        : cleaned.copyWith(mainIds: [...cleaned.mainIds, animeId]);
  }

  factory SeriesGroup.fromJson(Map<String, dynamic> json) => SeriesGroup(
    id: json['id']?.toString() ?? '',
    title: json['title'] as String? ?? '',
    posterUrl: json['posterUrl'] as String? ?? '',
    mainIds: (json['mainIds'] as List? ?? const [])
        .map((item) => '$item')
        .where((item) => item.isNotEmpty)
        .toList(),
    sideIds: (json['sideIds'] as List? ?? const [])
        .map((item) => '$item')
        .where((item) => item.isNotEmpty)
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'posterUrl': posterUrl,
    'mainIds': mainIds,
    'sideIds': sideIds,
  };
}
