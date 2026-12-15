import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import '../ui/dialog_actions.dart';
import 'backup_device.dart';
import 'local_backup.dart';

Future<void> exportArchive(
  BuildContext context,
  RecordRepository repository,
) async {
  try {
    var includeMemories = false;
    var includeVoices = false;
    var includeSongs = false;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => ToolConfirmation(
          title: '要带走哪些内容？',
          confirm: '导出',
          icon: Icons.file_upload_outlined,
          body: ListTileTheme(
            contentPadding: EdgeInsets.zero,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('副本包含记录、相册和本机原件，也可能包含私密内容。ZIP 文件未加密，请妥善保管。'),
                const SizedBox(height: 14),
                const TianlaiRule(),
                const SizedBox(height: 12),
                Text('还可以带上', style: Theme.of(context).textTheme.titleMedium),
                CheckboxListTile(
                  title: const Text('包含原曲文件'),
                  subtitle: const Text('歌曲资料与歌单始终导出'),
                  value: includeSongs,
                  onChanged: (v) => update(() => includeSongs = v ?? false),
                ),
                CheckboxListTile(
                  title: const Text('包含音色与试听文件'),
                  value: includeVoices,
                  onChanged: (v) => update(() => includeVoices = v ?? false),
                ),
                CheckboxListTile(
                  title: const Text('包含陪伴记忆与会话'),
                  value: includeMemories,
                  onChanged: (v) => update(() => includeMemories = v ?? false),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (proceed != true || !context.mounted) return;
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-');
    final target = File(
      path.join(
        repository.supportDirectory.path,
        'exports',
        'tianlai-$stamp.zip',
      ),
    );
    final result = await LocalBackupStore(repository).exportTo(
      target,
      includeMemories: includeMemories,
      includeVoices: includeVoices,
      includeSongs: includeSongs,
    );
    final saved = await BackupDevice.saveExport(
      result.file.path,
      path.basename(result.file.path),
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved
              ? '已导出本机资料（${result.bytes} 字节）'
              : '已生成本机导出包：${result.file.path}',
        ),
        duration: const Duration(seconds: 8),
      ),
    );
  } catch (error) {
    if (context.mounted) showFailure(context, error);
  }
}

Future<void> restoreArchive(
  BuildContext context,
  RecordRepository repository,
) async {
  try {
    final selected = await BackupDevice.pickImport();
    if (selected == null || !context.mounted) return;
    final backup = LocalBackupStore(repository);
    final review = await backup.reviewImport(File(selected));
    if (!context.mounted) return;
    if (review.alreadyRestored) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(review.summary)));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ToolConfirmation(
        title: '并入这台手机？',
        icon: Icons.file_download_outlined,
        body: Text(review.summary),
        confirm: '确认恢复',
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final result = await backup.importFrom(File(selected));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.skipped ? '这份备份已经恢复过了，手机里的内容没有变化。' : '本机资料已恢复。'),
        duration: const Duration(seconds: 6),
      ),
    );
  } catch (error) {
    if (context.mounted) showFailure(context, error);
  }
}
