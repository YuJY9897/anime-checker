import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_controller.dart';
import '../../core/format/date_text.dart';
import '../../data/models/models.dart';

class BackupScreen extends ConsumerWidget {
  const BackupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(appControllerProvider);
    final last = controller.data.lastBackupAt;
    final needsBackup =
        last == null ||
        DateTime.now().difference(last) > const Duration(days: 14);
    return Scaffold(
      appBar: AppBar(title: const Text('백업')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '마지막 백업',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    last == null
                        ? '아직 백업하지 않았어요'
                        : formatDotDate(last, withTime: true),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _backupAgeText(last),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (needsBackup) ...[
                    const SizedBox(height: 8),
                    Text(
                      '오래 백업하지 않았어요. JSON 백업을 저장해 두는 걸 권장합니다.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.secondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.ios_share),
                  onPressed: () => controller.shareBackup(),
                  label: const Text('JSON 내보내기'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.file_open),
                  onPressed: () async {
                    try {
                      final backup = await controller.pickBackup();
                      if (backup != null && context.mounted) {
                        _confirmRestore(context, controller, backup);
                      }
                    } catch (e) {
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            e is FormatException
                                ? '불러오지 못했어요. ${e.message}'
                                : '파일을 불러오지 못했어요. 다시 시도해 주세요.',
                          ),
                        ),
                      );
                    }
                  },
                  label: const Text('JSON 불러오기'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _Summary(controller: controller),
          const SizedBox(height: 12),
          _Diagnostics(controller: controller),
        ],
      ),
    );
  }

  String _backupAgeText(DateTime? last) {
    if (last == null) return '백업 파일을 한 번 만들어두면 폰을 바꿀 때도 복원할 수 있어요.';
    final days = DateTime.now().difference(last).inDays;
    if (days <= 0) return '오늘 백업했어요.';
    return '$days일 전에 백업했어요.';
  }

  void _confirmRestore(
    BuildContext context,
    AppController controller,
    AppData backup,
  ) {
    final summary = controller.summarize(backup);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('복원할까요?'),
        content: Text(
          '전체 ${summary.total}개, 보류 ${summary.dropped}개, 찜 ${summary.wish}개, 시청 기록 ${summary.watched}개를 불러옵니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () async {
              // 화면이 닫히기 전에 잡아 둔다. 닫힌 뒤의 context로는
              // 알림을 띄울 수 없다.
              final messenger = ScaffoldMessenger.of(context);
              Navigator.pop(context);
              try {
                await controller.restoreBackup(backup);
              } catch (_) {
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text('복원하지 못했어요. 기기 저장 공간을 확인해 주세요.'),
                  ),
                );
              }
            },
            child: const Text('복원'),
          ),
        ],
      ),
    );
  }
}

class _Diagnostics extends StatelessWidget {
  const _Diagnostics({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final diagnostics = controller.diagnostics();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '데이터 진단',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            Text('포스터 없음 ${diagnostics.noPoster}개'),
            Text('시즌 정보 없음 ${diagnostics.noSeason}개'),
            Text('장르 정보 없음 ${diagnostics.noGenre}개'),
            Text('보류 ${diagnostics.dropped}개'),
            Text('메모 ${diagnostics.notes}개'),
          ],
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final summary = controller.summarize(controller.data);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '현재 데이터',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            Text('전체 ${summary.total}개'),
            Text('보류 ${summary.dropped}개'),
            Text('찜 ${summary.wish}개'),
            Text('시청 기록 ${summary.watched}개'),
          ],
        ),
      ),
    );
  }
}
