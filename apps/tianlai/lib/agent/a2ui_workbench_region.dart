import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:a2ui_flutter/basic_catalog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'agent_contract.dart';

typedef A2uiWorkbenchAction =
    Future<void> Function(String name, Map<String, dynamic> context);

/// Renders the agent's changing task and memory state through the A2UI
/// transport and Flutter renderer. The surrounding workbench remains native
/// Flutter so the generated surface can stay small and permission-bounded.
class A2uiWorkbenchRegion extends StatefulWidget {
  const A2uiWorkbenchRegion({
    super.key,
    required this.tasks,
    required this.proposals,
    required this.onAction,
  });

  final List<AgentTask> tasks;
  final List<AgentMemoryProposal> proposals;
  final A2uiWorkbenchAction onAction;

  @override
  State<A2uiWorkbenchRegion> createState() => _A2uiWorkbenchRegionState();
}

class _A2uiWorkbenchRegionState extends State<A2uiWorkbenchRegion> {
  static const _surfaceId = 'agent-workbench-dynamic';
  static final _catalog = CatalogImplementation(
    id: 'https://tianlai.app/a2ui/agent/catalog.json',
    schemaId: 'https://tianlai.app/a2ui/agent/catalog.json',
    title: '天籁之声 Agent 工作台',
    description: '受控的任务、记忆提议和确认动作组件目录。',
    protocolVersion: A2uiProtocolVersion.v1_0,
    instructions: '只使用这些组件表达任务进度、记忆提议和用户确认。',
    components: [
      BasicComponents.column,
      BasicComponents.row,
      BasicComponents.text,
      BasicComponents.button,
      BasicComponents.divider,
    ],
    functions: BasicCatalog.v1_0(locale: 'zh-CN').functions.values.toList(),
    definitions: BasicComponents.api.definitions,
  );

  late final MessageProcessor<ComponentImplementation> _processor;
  SurfaceModel<ComponentImplementation>? _surface;
  Object? _error;
  bool _created = false;

  @override
  void initState() {
    super.initState();
    _processor = MessageProcessor<ComponentImplementation>(
      catalogs: [_catalog],
      onAction: _handleAction,
      onError: (error) {
        if (mounted) setState(() => _error = error);
      },
    );
    _processor.model.onSurfaceCreated.subscribe((surface) {
      if (surface.id != _surfaceId) return;
      if (mounted) {
        setState(() {
          _surface = surface;
          _error = null;
        });
      } else {
        _surface = surface;
      }
    });
    _processor.model.onSurfaceDeleted.subscribe((id) {
      if (id != _surfaceId || !mounted) return;
      setState(() => _surface = null);
    });
    _render(widget.tasks, widget.proposals);
  }

  @override
  void didUpdateWidget(covariant A2uiWorkbenchRegion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.tasks, widget.tasks) ||
        !listEquals(oldWidget.proposals, widget.proposals)) {
      _render(widget.tasks, widget.proposals);
    }
  }

  @override
  void dispose() {
    _processor.dispose();
    super.dispose();
  }

  void _handleAction(A2uiRendererAction action) {
    widget.onAction(action.name, action.context);
  }

  void _render(List<AgentTask> tasks, List<AgentMemoryProposal> proposals) {
    try {
      final messages = <Map<String, dynamic>>[];
      final createSurface = !_created;
      if (createSurface) {
        messages.add({
          'version': '1.0',
          'createSurface': {'surfaceId': _surfaceId, 'catalogId': _catalog.id},
        });
      }
      messages.add({
        'version': '1.0',
        'updateComponents': {
          'surfaceId': _surfaceId,
          'components': _components(tasks, proposals),
        },
      });
      _processor.processMessages(messages);
      _created = true;
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  List<Map<String, dynamic>> _components(
    List<AgentTask> tasks,
    List<AgentMemoryProposal> proposals,
  ) {
    final children = <String>['dynamic-title'];
    final components = <Map<String, dynamic>>[
      {
        'id': 'dynamic-title',
        'component': 'Text',
        'text': 'Agent 动态区域',
        'variant': 'h4',
      },
    ];

    if (tasks.isEmpty && proposals.isEmpty) {
      children.add('dynamic-empty');
      components.add({
        'id': 'dynamic-empty',
        'component': 'Text',
        'text': '暂无需要你处理的任务或记忆提议',
        'variant': 'caption',
      });
    }

    if (tasks.isNotEmpty) {
      children.add('task-heading');
      components.add({
        'id': 'task-heading',
        'component': 'Text',
        'text': '进行中的任务',
        'variant': 'caption',
      });
      for (var index = 0; index < tasks.length; index++) {
        final task = tasks[index];
        final id = 'task_$index';
        children.add(id);
        components.add({
          'id': id,
          'component': 'Text',
          'text':
              '${task.title} · ${_taskStatus(task.status)} · 第 ${task.currentStep + 1} 步',
        });
        final actionsId = '${id}_actions';
        final pauseId = '${id}_pause';
        final resumeId = '${id}_resume';
        final cancelId = '${id}_cancel';
        children.add(actionsId);
        components.add({
          'id': actionsId,
          'component': 'Row',
          'children': [pauseId, resumeId, cancelId],
          'align': 'start',
        });
        for (final button in [
          (id: pauseId, label: '暂停', action: 'pauseTask'),
          (id: resumeId, label: '恢复', action: 'resumeTask'),
          (id: cancelId, label: '取消', action: 'cancelTask'),
        ]) {
          components.add(
            _taskButton(
              id: button.id,
              label: button.label,
              action: button.action,
              taskId: task.id,
            ),
          );
          components.add(_taskLabel(button.id, button.label));
        }
        final ruleId = '${id}_rule';
        children.add(ruleId);
        components.add({'id': ruleId, 'component': 'Divider'});
      }
    }

    if (proposals.isNotEmpty) {
      children.add('memory-heading');
      components.add({
        'id': 'memory-heading',
        'component': 'Text',
        'text': '待确认记忆',
        'variant': 'caption',
      });
      for (var index = 0; index < proposals.length; index++) {
        final proposal = proposals[index];
        final id = 'memory_$index';
        final confirmId = '${id}_confirm';
        final rejectId = '${id}_reject';
        final confirmLabel = '${confirmId}_label';
        final rejectLabel = '${rejectId}_label';
        children.add(id);
        components.add({
          'id': id,
          'component': 'Column',
          'children': ['${id}_text', '${id}_actions'],
          'align': 'stretch',
        });
        components.add({
          'id': '${id}_text',
          'component': 'Text',
          'text': proposal.text,
        });
        components.add({
          'id': '${id}_actions',
          'component': 'Row',
          'children': [confirmId, rejectId],
          'align': 'start',
        });
        components.add({
          'id': confirmId,
          'component': 'Button',
          'variant': 'borderless',
          'child': confirmLabel,
          'action': {
            'event': {
              'name': 'confirmMemory',
              'context': {'proposalId': proposal.id},
            },
          },
        });
        components.add({
          'id': confirmLabel,
          'component': 'Text',
          'text': '确认记住',
        });
        components.add({
          'id': rejectId,
          'component': 'Button',
          'variant': 'borderless',
          'child': rejectLabel,
          'action': {
            'event': {
              'name': 'rejectMemory',
              'context': {'proposalId': proposal.id},
            },
          },
        });
        components.add({
          'id': rejectLabel,
          'component': 'Text',
          'text': '暂不记住',
        });
        final ruleId = '${id}_rule';
        children.add(ruleId);
        components.add({'id': ruleId, 'component': 'Divider'});
      }
    }

    components.insert(0, {
      'id': 'root',
      'component': 'Column',
      'children': children,
      'align': 'stretch',
    });
    return components;
  }

  Map<String, dynamic> _taskButton({
    required String id,
    required String label,
    required String action,
    required String taskId,
  }) => {
    'id': id,
    'component': 'Button',
    'variant': 'borderless',
    'child': '${id}_label',
    'action': {
      'event': {
        'name': action,
        'context': {'taskId': taskId},
      },
    },
  };

  Map<String, dynamic> _taskLabel(String id, String label) => {
    'id': '${id}_label',
    'component': 'Text',
    'text': label,
  };

  String _taskStatus(AgentTaskStatus status) => switch (status) {
    AgentTaskStatus.pending => '待执行',
    AgentTaskStatus.running => '执行中',
    AgentTaskStatus.waitingForUser => '等待你',
    AgentTaskStatus.paused => '已暂停',
    AgentTaskStatus.partiallyCompleted => '部分完成',
    AgentTaskStatus.succeeded => '已完成',
    AgentTaskStatus.failed => '失败',
    AgentTaskStatus.cancelled => '已取消',
  };

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Text('动态区域暂时不可用', style: Theme.of(context).textTheme.bodySmall);
    }
    final surface = _surface;
    if (surface == null) return const SizedBox.shrink();
    return A2uiSurface(key: ObjectKey(surface), surface: surface);
  }
}
