import 'package:flutter/material.dart';

import '../companion/companion_memory.dart';
import '../ui/app_theme.dart';
import 'agent_artifact_cards.dart';
import 'agent_contract.dart';
import 'agent_task_runner.dart';
import 'task_output_actions.dart';

class TaskResultsSheet extends StatelessWidget {
  const TaskResultsSheet({
    super.key,
    required this.runner,
    required this.threadId,
    required this.lookups,
    required this.openSource,
    this.onReview,
  }) : progressTask = null;

  const TaskResultsSheet.progress({
    super.key,
    required this.runner,
    required this.threadId,
    required this.openSource,
    required AgentTask task,
  }) : onReview = null,
       progressTask = task,
       lookups = const [];

  final AgentTask? progressTask;
  final ValueChanged<CompletedLookup>? onReview;

  final AgentTaskRunner runner;
  final String threadId;
  final List<CompletedLookup> lookups;
  final Future<void> Function(String, int?, int?) openSource;

  @override
  Widget build(BuildContext context) {
    if (progressTask case final task?) return _progress(context, task);
    return SafeArea(
      child: ListView.builder(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        itemCount: lookups.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('整理结果', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  '只查手机上仍允许使用的资料，结果会随原文更新。',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: context.tianlai.muted),
                ),
              ],
            );
          }
          final task = lookups[index - 1];
          return ExpansionTile(
            key: PageStorageKey('lookup:${task.id}'),
            initiallyExpanded: index == 1,
            tilePadding: EdgeInsets.zero,
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            title: Text(task.title),
            subtitle: Text(dateLabel(task.finished, time: true)),
            children: [
              ListenableBuilder(
                listenable: runner.runtime.repository,
                builder: (context, _) => FutureBuilder(
                  future: runner.review(threadId, task.id),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const LinearProgressIndicator();
                    }
                    final sections = snapshot.data;
                    if (sections == null || sections.isEmpty) {
                      return const Text('暂时看不到这项结果，请稍后再试。');
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (sections.length > 1 && onReview != null)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: () => onReview!(task),
                              icon: const Icon(Icons.fact_check_outlined),
                              label: const Text('在线核对结果'),
                            ),
                          ),
                        TaskOutputActions(
                          key: ValueKey(task.id),
                          runner: runner,
                          threadId: threadId,
                          taskId: task.id,
                          sections: sections,
                        ),
                        for (final section in sections)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (section.title != task.title)
                                  Text(
                                    section.title,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleSmall,
                                  ),
                                ..._result(context, section),
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _progress(BuildContext context, AgentTask task) {
    final styles = Theme.of(context).textTheme;
    return SafeArea(
      child: ListenableBuilder(
        listenable: runner.runtime.repository,
        builder: (context, _) => FutureBuilder(
          future: runner.progress(threadId, task.id),
          builder: (context, snapshot) {
            final progress = snapshot.data;
            return ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              children: [
                Text(task.title, style: styles.titleLarge),
                const SizedBox(height: 6),
                Text('已完成的部分按现在允许查看的资料显示。', style: styles.bodySmall),
                const SizedBox(height: 16),
                if (snapshot.connectionState != ConnectionState.done)
                  const LinearProgressIndicator()
                else if (progress == null)
                  const Text('暂时无法查看，请返回对话核对任务。')
                else
                  for (final (index, step) in progress.steps.indexed) ...[
                    if (index > 0) const Divider(height: 24),
                    Text(
                      '${index + 1}. ${step.title}',
                      style: styles.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(switch (step.status) {
                      AgentTaskStepStatus.succeeded => '已完成',
                      AgentTaskStepStatus.running => '正在处理',
                      AgentTaskStepStatus.failed => '这一步未完成，请核对资料后重试。',
                      AgentTaskStepStatus.cancelled => '已取消',
                      AgentTaskStepStatus.pending => '待处理',
                    }, style: styles.bodySmall),
                    if (step.result case final result?)
                      ..._result(context, result),
                    if (progress.next case final next? when step.id == next.id)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => Navigator.pop(context, next),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: Text(
                            next.status == AgentTaskStatus.failed
                                ? '只重试这一步'
                                : '只做这一步',
                          ),
                        ),
                      ),
                  ],
              ],
            );
          },
        ),
      ),
    );
  }

  VoidCallback _open(AgentRecordResult source) =>
      () => openSource(source.id, source.revision, source.parentRevision);

  List<Widget> _result(BuildContext context, LookupSection section) {
    final data = section.data;
    final sources = section.sources;
    final day = data?['recordDay'] as String?;
    switch (data?['tool']) {
      case 'get_record':
      case 'search_records':
        return [
          if (sources.isEmpty) const Text('没找到相关手札。'),
          for (final source in sources)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(source.title.trim().isEmpty ? '查看手札' : source.title),
              subtitle: source.body.isEmpty
                  ? null
                  : Text(
                      source.body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
              trailing: const Icon(
                Icons.chevron_right_rounded,
                semanticLabel: '查看原文',
              ),
              onTap: _open(source),
            ),
        ];
      case 'query_life_metrics':
        return [
          AgentArtifactCard(
            recordDay: day,
            artifact: {
              'kind': 'life_metrics',
              ...data!['metrics'] as Map<String, Object?>,
            },
          ),
        ];
      case 'search_album_photos':
        return [
          AgentArtifactCard(
            recordDay: day,
            artifact: {'kind': 'album_photos', 'items': data!['photos']},
          ),
        ];
      case 'search_music_notes':
        final byId = {for (final source in sources) source.id: _open(source)};
        return [
          AgentArtifactCard(
            recordDay: day,
            artifact: {'kind': 'music_notes', 'items': data!['notes']},
            musicSource: (id) => byId[id],
          ),
        ];
      case 'list_active_memories':
        final memories = data!['memories'] as List<Map<String, Object?>>;
        return [
          if (memories.isEmpty) const Text('没有找到已确认的相关记忆。'),
          if (data['possibleMatches'] == true)
            const Text('这些记忆的意思可能相近，请先核对原文。'),
          for (final memory in memories)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(memory['text'] as String),
              trailing: const Icon(
                Icons.chevron_right_rounded,
                semanticLabel: '查看来源',
              ),
              onTap: () async {
                final origin =
                    await CompanionMemoryStore(
                      runner.runtime.database,
                    ).verifiedOrigin(
                      memory['id'] as String,
                      memory['revision'] as int,
                    );
                if (!context.mounted) return;
                if (origin == null) {
                  runner.runtime.repository.notifyChanged();
                  return;
                }
                final source = origin.source;
                await openSource(
                  source.id,
                  source.revision,
                  source.parentRevision,
                );
              },
            ),
        ];
      default:
        return [const Text('这一步的资料现在无法查看。')];
    }
  }
}
