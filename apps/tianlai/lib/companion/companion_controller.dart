import '../agent/agent_contract.dart';
import '../agent/agenda_suggestion.dart';
import '../agent/follow_ups.dart';
import '../album/album_store.dart';
import '../life/life_store.dart';
import '../records/record.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import 'companion_memory.dart';

/// 记录回顾的时间范围。边界都按本地日期计算，与记录列表的日期语义一致。
enum CompanionRecordRange {
  today('今天'),
  last7Days('最近 7 天'),
  thisMonth('本月'),
  all('全部');

  const CompanionRecordRange(this.label);

  final String label;

  DateTime? start(DateTime now) => switch (this) {
    CompanionRecordRange.today => DateTime(now.year, now.month, now.day),
    CompanionRecordRange.last7Days => DateTime(
      now.year,
      now.month,
      now.day - 6,
    ),
    CompanionRecordRange.thisMonth => DateTime(now.year, now.month),
    CompanionRecordRange.all => null,
  };

  DateTime? end(DateTime now) => switch (this) {
    CompanionRecordRange.thisMonth => DateTime(now.year, now.month + 1),
    CompanionRecordRange.all => null,
    _ => DateTime(now.year, now.month, now.day + 1),
  };
}

/// 找照片的时间范围。
enum CompanionPhotoRange {
  today('今天'),
  last30Days('最近 30 天'),
  all('全部');

  const CompanionPhotoRange(this.label);

  final String label;

  DateTime? start(DateTime now) => switch (this) {
    CompanionPhotoRange.today => DateTime(now.year, now.month, now.day),
    CompanionPhotoRange.last30Days => DateTime(
      now.year,
      now.month,
      now.day - 29,
    ),
    CompanionPhotoRange.all => null,
  };

  DateTime? end(DateTime now) => switch (this) {
    CompanionPhotoRange.all => null,
    _ => DateTime(now.year, now.month, now.day + 1),
  };
}

enum CompanionGreetingAction { createRecord, openAlbum }

class CompanionGreeting {
  const CompanionGreeting({required this.text, this.action});

  final String text;
  final CompanionGreetingAction? action;
}

enum CompanionLeadAction {
  viewEvidence,
  continueWork,
  capture,
  confirm,
  defer,
  close,
}

class CompanionLead {
  const CompanionLead({
    required this.id,
    required this.title,
    required this.summary,
    required this.sourceLabel,
    required this.evidenceLabel,
    required this.updatedAt,
    required this.statusLabel,
    required this.actions,
    this.sourceId,
    this.photoId,
    this.taskId,
    this.memoryProposalId,
  });

  final String id;
  final String title;
  final String summary;
  final String sourceLabel;
  final String evidenceLabel;
  final DateTime updatedAt;
  final String statusLabel;
  final List<CompanionLeadAction> actions;
  final String? sourceId;
  final String? photoId;
  final String? taskId;
  final String? memoryProposalId;
}

class CompanionAgentData {
  const CompanionAgentData({
    required this.providerName,
    required this.providerConfigured,
    required this.thread,
    required this.messages,
    required this.tasks,
    required this.proposals,
    required this.confirmations,
    required this.leads,
  });

  final String providerName;
  final bool providerConfigured;
  final AgentThread thread;
  final List<AgentMessage> messages;
  final List<AgentTask> tasks;
  final List<AgentMemoryProposal> proposals;
  final List<AgentToolConfirmation> confirmations;
  final List<CompanionLead> leads;

  bool get hasFailedMessage =>
      messages.lastOrNull?.status == AgentMessageStatus.failed;

  bool get isEmpty => leads.isEmpty;
}

typedef CompanionAudio = ({
  String entryId,
  String? recordingId,
  String? attachmentId,
  String caption,
  DateTime createdAt,
});

class CompanionResults {
  const CompanionResults({
    required this.records,
    required this.photos,
    required this.query,
    this.memories = const [],
    this.related = false,
    this.followUps = const [],
    this.audioByRecord,
  });
  final List<RecordEntry> records;
  final List<AlbumPhotoHit> photos;
  final String query;
  final List<CompanionMemory> memories;
  final bool related;
  final List<FollowUp> followUps;
  final Map<String, List<CompanionAudio>>? audioByRecord;
  bool get hasQuery => query.isNotEmpty;
}

DateTime reviewDay(DateTime now) =>
    DateTime(now.year, now.month, now.day - (now.hour < 5 ? 1 : 0));

class CompanionData extends CompanionResults {
  final AgendaHint? externalHint;
  const CompanionData({
    this.externalHint,
    this.agendaPausedUntil = const {},
    this.stoppedOverdue = const {},
    this.snoozedOverdue = const {},
    required this.greeting,
    required super.records,
    required super.photos,
    required super.query,
    required this.agent,
    required this.deferredLeadIds,
    required this.weekRecordings,
    required this.healthDays,
    required this.todayRecords,
    required this.agendaDate,
    required this.reviewDate,
    required this.reviewCount,
    required this.completedCount,
    required this.agendaMemories,
    this.steps = const {},
    required this.albumPhotoCount,
  });

  final CompanionGreeting greeting;
  final Map<AgendaKind, DateTime> agendaPausedUntil;
  final Set<String> stoppedOverdue;
  final Map<String, DateTime> snoozedOverdue;
  final CompanionAgentData agent;
  final Set<String> deferredLeadIds;
  final int weekRecordings;
  final int healthDays;
  final int todayRecords;
  final DateTime agendaDate;
  final DateTime reviewDate;
  final int reviewCount;
  final int completedCount;
  final Iterable<CompanionMemory> agendaMemories;
  Iterable<String> get recentMemories => agendaMemories.map((m) => m.text);
  final Map<DateTime, int> steps;
  final int albumPhotoCount;
}

/// 根据本地时间和本机真实数据生成一条问候。
///
/// 只陈述可以核对的记录数、最后一条标题和照片数；没有数据时给出可开始
/// 的动作，不推断心情，也不把资料说成 AI 已经读过。
CompanionGreeting buildCompanionGreeting({
  required DateTime now,
  required List<RecordEntry> weekRecords,
  required RecordEntry? latest,
  required int photoCount,
}) {
  final todayStart = DateTime(now.year, now.month, now.day);
  final todayRecords = weekRecords
      .where((entry) => !entry.createdAt.isBefore(todayStart))
      .toList();
  final photoSentence = photoCount > 0 ? '相册有 $photoCount 张照片。' : '相册还没有照片。';
  final String fact;
  if (todayRecords.isNotEmpty) {
    fact =
        '今天写了 ${todayRecords.length} 条，'
        '最后一条是《${todayRecords.first.displayTitle}》。';
  } else if (weekRecords.isNotEmpty) {
    fact =
        '今天还没有记录；最近 7 天写了 ${weekRecords.length} 条，'
        '最后一条是《${weekRecords.first.displayTitle}》。';
  } else if (latest != null) {
    fact =
        '最近 7 天还没有记录，'
        '上次是 ${dateLabel(latest.createdAt)}《${latest.displayTitle}》。';
  } else {
    fact = '还没有记录。';
  }
  final action = latest == null
      ? CompanionGreetingAction.createRecord
      : photoCount == 0
      ? CompanionGreetingAction.openAlbum
      : null;
  return CompanionGreeting(
    text: '${timeOfDayGreeting(now)}$fact$photoSentence',
    action: action,
  );
}

String timeOfDayGreeting(DateTime now) {
  final hour = now.hour;
  if (hour >= 5 && hour < 11) return '早上好。';
  if (hour >= 11 && hour < 13) return '中午好。';
  if (hour >= 13 && hour < 18) return '下午好。';
  if (hour >= 18 && hour < 23) return '晚上好。';
  return '夜深了。';
}

/// 陪伴页的数据读取。只做本机查询，不发起网络请求。
class CompanionController {
  CompanionController(this.repository, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final RecordRepository repository;
  final DateTime Function() _now;

  CompanionRecordRange recordRange = CompanionRecordRange.last7Days;
  CompanionPhotoRange photoRange = CompanionPhotoRange.last30Days;
  String query = '';

  bool get hasQuery => query.trim().isNotEmpty;

  // Capture all filters before the first await. Typing never loads the chat
  // thread, model provider, calendar or the rest of the home screen.
  Future<CompanionResults> load({
    bool lookupOnly = false,
    CompanionRecordRange? audioRange,
  }) => hasQuery || lookupOnly || audioRange != null
      ? _search(audioRange)
      : loadHome();

  Future<CompanionResults> _search(CompanionRecordRange? audioRange) async {
    final now = _now();
    final keyword = query.trim();
    final term = keyword.toLowerCase();
    final recordsRange = audioRange ?? recordRange;
    final photosRange = photoRange;
    final records = await repository.recordsInRange(
      search: keyword,
      from: recordsRange.start(now),
      until: recordsRange.end(now),
    );
    if (audioRange != null) {
      final audio = await _audioFor(records, keyword);
      return CompanionResults(
        query: keyword,
        records: records
            .where((record) => audio.containsKey(record.id))
            .toList(),
        audioByRecord: audio,
        photos: const [],
      );
    }
    final photos = await repository.album.searchPhotos(
      search: keyword,
      from: photosRange.start(now),
      until: photosRange.end(now),
    );
    if (term.isEmpty) {
      return CompanionResults(query: keyword, records: records, photos: photos);
    }
    final tasks = await FollowUpStore(repository.agent).active();
    final memories = await CompanionMemoryStore(
      repository.database,
    ).list(forModel: true);
    final exact = memories
        .where((m) => m.text.toLowerCase().contains(term))
        .toList();
    final related = exact.isEmpty && query.trim() == keyword
        ? await repository.agent.memorySearch.find(
            keyword,
            cancelled: () => query.trim() != keyword,
          )
        : const [];
    return CompanionResults(
      query: keyword,
      records: records,
      photos: photos,
      related: related.isNotEmpty,
      memories: exact.isNotEmpty
          ? exact
          : [for (final hit in related) hit.memory],
      followUps: tasks
          .where((item) => item.task.title.toLowerCase().contains(term))
          .toList(),
    );
  }

  // Keep the existing text, addition and date filters. Read only links for
  // matching records. A recording with several segments is one playback item.
  Future<Map<String, List<CompanionAudio>>> _audioFor(
    List<RecordEntry> records,
    String keyword,
  ) async {
    final result = <String, List<CompanionAudio>>{};
    for (var start = 0; start < records.length; start += 400) {
      final ids = records.skip(start).take(400).map((e) => e.id).toList();
      final marks = List.filled(ids.length, '?').join(',');
      final rows = await repository.database.rawQuery(
        '''
        SELECT coalesce(e.parent_id, e.id) AS root, e.id, e.created_at,
          em.recording_id, em.media_id,
          coalesce(nullif(m.display_name, ''), nullif(e.title, ''), substr(e.body, 1, 64)) AS caption
        FROM entries e JOIN entry_media em ON em.entry_id = e.id
        LEFT JOIN media_originals m ON m.id = em.media_id
        WHERE (e.id IN ($marks) OR e.parent_id IN ($marks))
          AND (em.recording_id IS NOT NULL OR m.kind = 'audio')
        ORDER BY instr(lower(e.title || char(10) || e.body), lower(?)) > 0 DESC,
          e.created_at, e.id, em.ordinal
      ''',
        [...ids, ...ids, keyword],
      );
      for (final row in rows) {
        (result[row['root'] as String] ??= []).add((
          entryId: row['id'] as String,
          recordingId: row['recording_id'] as String?,
          attachmentId: row['media_id'] as String?,
          caption: row['caption'] as String,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            row['created_at'] as int,
          ),
        ));
      }
    }
    return result;
  }

  static const _pauseLength = Duration(days: 7);

  Future<void> snoozeOverdueSuggestion(FollowUp item, DateTime until) =>
      _updateOverdue(item, until: until);

  Future<void> resumeOverdueSuggestion(FollowUp item, DateTime until) =>
      _updateOverdue(item, resumeFrom: until);

  Future<void> stopOverdueSuggestion(FollowUp item) => _updateOverdue(item);

  // Validate the complete snapshot inside the same transaction as the change.
  // Returning to the original due time must not revive an old screen's action.
  Future<void> _updateOverdue(
    FollowUp item, {
    DateTime? until,
    DateTime? resumeFrom,
  }) => repository.database.transaction((txn) async {
    final now = _now();
    final at = item.at;
    final current = await txn.query(
      'agent_tasks',
      columns: ['id'],
      where: 'id = ? AND status = ? AND input_json = ? AND title = ?',
      whereArgs: [
        item.task.id,
        AgentTaskStatus.waitingForUser.storageName,
        item.task.inputJson,
        item.task.title,
      ],
    );
    if (current.isEmpty || at == null || at.isAfter(now)) {
      throw const RecordConflict('这项待办的安排已变更，请重新查看。');
    }
    final id = agendaOverdueId(item.task.id, at);
    final snooze = '$agendaSnoozePrefix$id';
    if (resumeFrom != null) {
      await txn.delete(
        'companion_deferred_leads',
        where: 'lead_id = ? AND deferred_at = ?',
        whereArgs: [snooze, resumeFrom.millisecondsSinceEpoch],
      );
      return;
    }
    if (until != null) {
      if (!until.isAfter(now)) {
        throw const RecordConflict('请选择一个还没到的时间。');
      }
      final stopped = await txn.query(
        'companion_deferred_leads',
        where: 'lead_id = ?',
        whereArgs: [id],
      );
      if (stopped.isNotEmpty) throw const RecordConflict('这项建议已经停止。');
    } else {
      await txn.delete(
        'companion_deferred_leads',
        where: 'lead_id = ?',
        whereArgs: [snooze],
      );
    }
    await txn.rawInsert(
      'INSERT OR REPLACE INTO companion_deferred_leads (lead_id, deferred_at) VALUES (?, ?)',
      [until == null ? id : snooze, (until ?? now).millisecondsSinceEpoch],
    );
  });

  Future<Map<String, DateTime>> _snoozedOverdue(DateTime now) async {
    final rows = await repository.database.query(
      'companion_deferred_leads',
      columns: ['lead_id', 'deferred_at'],
      where: 'lead_id LIKE ? AND deferred_at > ?',
      whereArgs: ['$agendaSnoozePrefix%', now.millisecondsSinceEpoch],
    );
    return {
      for (final row in rows)
        (row['lead_id'] as String).substring(agendaSnoozePrefix.length):
            DateTime.fromMillisecondsSinceEpoch(row['deferred_at'] as int),
    };
  }

  Future<Set<String>> _stoppedOverdue() async {
    final rows = await repository.database.query(
      'companion_deferred_leads',
      columns: ['lead_id'],
      where: 'lead_id LIKE ?',
      whereArgs: ['$agendaOverduePrefix%'],
    );
    return {for (final row in rows) row['lead_id'] as String};
  }

  Future<DateTime> pauseSuggestion(AgendaKind kind) async {
    final started = _now();
    await repository.deferCompanionLead(kind.pauseId, started);
    return started;
  }

  Future<void> undoSuggestionPause(AgendaKind kind, DateTime started) async {
    await repository.database.delete(
      'companion_deferred_leads',
      where: 'lead_id = ? AND deferred_at = ?',
      whereArgs: [kind.pauseId, started.millisecondsSinceEpoch],
    );
  }

  Future<Map<AgendaKind, DateTime>> _agendaPauses(DateTime now) async {
    final rows = await repository.database.query(
      'companion_deferred_leads',
      where: "lead_id LIKE 'agenda-pause-%' AND deferred_at > ?",
      whereArgs: [now.subtract(_pauseLength).millisecondsSinceEpoch],
    );
    return {
      for (final row in rows)
        for (final kind in AgendaKind.values)
          if (row['lead_id'] == kind.pauseId)
            kind: DateTime.fromMillisecondsSinceEpoch(
              row['deferred_at'] as int,
            ).add(_pauseLength),
    };
  }

  Future<CompanionData> loadHome() async {
    final now = _now();
    final day = reviewDay(now);
    final today = DateTime(now.year, now.month, now.day);
    final recordsRange = recordRange;
    final photosRange = photoRange;
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final weekStart = DateTime(now.year, now.month, now.day - 6);
    final weekRecords = await repository.recordsInRange(
      from: weekStart,
      until: tomorrow,
    );
    final latest = weekRecords.isNotEmpty
        ? weekRecords.first
        : await repository.latest();
    final photoCount = await repository.album.count();
    final records = await repository.recordsInRange(
      from: recordsRange.start(now),
      until: recordsRange.end(now),
    );
    final photos = await repository.album.searchPhotos(
      from: photosRange.start(now),
      until: photosRange.end(now),
    );
    final deferredLeadIds = await repository.deferredCompanionLeadIds(now);
    final history = await LifeStore.of(
      repository,
    ).history(days: 7, endDay: now);
    final todayCount = weekRecords
        .where((entry) => !entry.createdAt.isBefore(today))
        .length;
    return CompanionData(
      agendaPausedUntil: await _agendaPauses(now),
      stoppedOverdue: await _stoppedOverdue(),
      snoozedOverdue: await _snoozedOverdue(now),
      externalHint: await repository.agent.externalBrief.hint(),
      agendaMemories: deferredLeadIds.contains(agendaDismissId)
          ? const []
          : await _agendaMemories(),
      greeting: buildCompanionGreeting(
        now: now,
        weekRecords: weekRecords,
        latest: latest,
        photoCount: photoCount,
      ),
      records: records,
      photos: photos,
      query: '',
      agent: await _loadAgent(records: weekRecords, photos: photos),
      deferredLeadIds: deferredLeadIds,
      weekRecordings: weekRecords
          .where(
            (entry) =>
                entry.primaryKind == 'recording' ||
                entry.primaryKind == 'audio',
          )
          .length,
      healthDays: history.where((day) => day.metrics.hasNumbers).length,
      todayRecords: todayCount,
      agendaDate: today,
      reviewDate: day,
      reviewCount: day == today
          ? todayCount
          : weekRecords
                .where(
                  (entry) =>
                      !entry.createdAt.isBefore(day) &&
                      entry.createdAt.isBefore(today),
                )
                .length,
      completedCount: now.hour >= 18 || now.hour < 5
          ? (await FollowUpStore(repository.agent).completedOn(day)).length
          : 0,
      steps: {
        for (final day in history)
          if (day.metrics.steps case final reading?) day.day: reading.value,
      },
      albumPhotoCount: photoCount,
    );
  }

  Future<Iterable<CompanionMemory>> _agendaMemories() async {
    final active = await CompanionMemoryStore(
      repository.database,
    ).list(forModel: true);
    final candidates = [
      for (final m in active)
        if (isBriefAgendaMemory(m.text)) m,
    ];
    // The agenda rebuilds every minute, even when the home snapshot hasn't
    // changed. Recheck expiry each time it reads the local candidates.
    return candidates.where((m) => m.expiresAt?.isAfter(_now()) ?? true);
  }

  Future<CompanionAgentData> _loadAgent({
    required List<RecordEntry> records,
    required List<AlbumPhotoHit> photos,
  }) async {
    final runtime = repository.agent;
    final thread = await runtime.generalThread();
    final messages = await runtime.messages(thread.id);
    final tasks = await runtime.tasks(includeFinished: false);
    final proposals = await runtime.memoryProposals(
      status: AgentMemoryProposalStatus.pending,
    );
    final confirmations = await runtime.toolConfirmations(pendingOnly: true);
    final availability = await runtime.availability();
    final sourceRecords = <String, AgentRecordResult>{};
    for (final proposal in proposals) {
      final source = await runtime.memoryProposalSource(proposal);
      if (source != null) sourceRecords[proposal.id] = source;
    }
    final taskSteps = <String, List<AgentTaskStep>>{};
    for (final task in tasks) {
      taskSteps[task.id] = await runtime.taskSteps(task.id);
    }
    return CompanionAgentData(
      providerName: availability.name,
      providerConfigured: availability.configured,
      thread: thread,
      messages: messages,
      tasks: tasks,
      proposals: proposals,
      confirmations: confirmations,
      leads: _buildLeads(
        messages: messages,
        tasks: tasks,
        taskSteps: taskSteps,
        proposals: proposals,
        confirmations: confirmations,
        sourceRecords: sourceRecords,
        records: records,
        photos: photos,
      ),
    );
  }

  List<CompanionLead> _buildLeads({
    required List<AgentMessage> messages,
    required List<AgentTask> tasks,
    required Map<String, List<AgentTaskStep>> taskSteps,
    required List<AgentMemoryProposal> proposals,
    required List<AgentToolConfirmation> confirmations,
    required Map<String, AgentRecordResult> sourceRecords,
    required List<RecordEntry> records,
    required List<AlbumPhotoHit> photos,
  }) {
    final leads = <CompanionLead>[];
    for (final confirmation in confirmations) {
      leads.add(
        CompanionLead(
          id: 'confirmation:${confirmation.id}',
          title: '有一项操作等你确认',
          summary: _confirmationSummary(confirmation),
          sourceLabel: '任务操作 · ${_toolLabel(confirmation.toolName)}',
          evidenceLabel: '回到对话，看看确认后会做什么',
          updatedAt: confirmation.updatedAt,
          statusLabel: '等待你确认',
          actions: const [
            CompanionLeadAction.continueWork,
            CompanionLeadAction.defer,
            CompanionLeadAction.close,
          ],
        ),
      );
    }
    for (final proposal in proposals) {
      final source = sourceRecords[proposal.id];
      leads.add(
        CompanionLead(
          id: 'memory:${proposal.id}',
          title: '确认一条记忆',
          summary: source == null ? '这份来源已变化，请重新核对。' : proposal.text,
          sourceLabel: source == null ? '来源已失效' : '本人记录 · ${source.title}',
          evidenceLabel: source == null
              ? '来源已失效，需要重新核对'
              : '来源：${dateLabel(DateTime.fromMillisecondsSinceEpoch(source.occurredAt))}',
          updatedAt: proposal.updatedAt,
          statusLabel: source == null ? '需要重新核对' : '待确认',
          actions: [
            if (source != null) ...[
              CompanionLeadAction.viewEvidence,
              CompanionLeadAction.confirm,
            ],
            CompanionLeadAction.defer,
            CompanionLeadAction.close,
          ],
          sourceId: source?.id,
          memoryProposalId: proposal.id,
        ),
      );
    }
    for (final task in tasks) {
      if (task.status == AgentTaskStatus.paused) continue;
      if (FollowUp.fromTask(task) != null) continue;
      final steps = taskSteps[task.id] ?? const <AgentTaskStep>[];
      final step = steps
          .where((item) => item.position >= task.currentStep)
          .firstOrNull;
      leads.add(
        CompanionLead(
          id: 'task:${task.id}',
          title: task.title,
          summary: step == null ? '任务已到最后一步' : step.title,
          sourceLabel: 'Agent 任务',
          evidenceLabel:
              '第 ${task.currentStep + 1} 步 · ${_taskStatus(task.status)}',
          updatedAt: task.updatedAt,
          statusLabel: _taskStatus(task.status),
          actions: const [
            CompanionLeadAction.continueWork,
            CompanionLeadAction.defer,
            CompanionLeadAction.close,
          ],
          taskId: task.id,
        ),
      );
    }
    final latestPending = messages.lastOrNull;
    if (latestPending != null &&
        (latestPending.status == AgentMessageStatus.waiting ||
            latestPending.status == AgentMessageStatus.processing ||
            latestPending.status == AgentMessageStatus.failed)) {
      leads.add(
        CompanionLead(
          id: 'message:${latestPending.id}',
          title: switch (latestPending.status) {
            AgentMessageStatus.failed => '上一件事处理失败',
            AgentMessageStatus.processing => '正在处理上一件事',
            _ => '继续上一件事',
          },
          summary: latestPending.text,
          sourceLabel: '当前会话',
          evidenceLabel: switch (latestPending.status) {
            AgentMessageStatus.failed => '可以回到对话重试',
            AgentMessageStatus.processing => '正在查找本地资料',
            _ => '消息仍在等待本地处理',
          },
          updatedAt: latestPending.createdAt,
          statusLabel: switch (latestPending.status) {
            AgentMessageStatus.failed => '需要重试',
            AgentMessageStatus.processing => '处理中',
            _ => '等待处理',
          },
          actions: const [
            CompanionLeadAction.continueWork,
            CompanionLeadAction.defer,
            CompanionLeadAction.close,
          ],
        ),
      );
    }
    AgentMessage? latestAnswered;
    for (final message in messages.reversed) {
      if (message.role == AgentMessageRole.assistant &&
          message.status == AgentMessageStatus.done) {
        latestAnswered = message;
        break;
      }
    }
    if (leads.isEmpty &&
        latestAnswered != null &&
        latestAnswered.citations.isNotEmpty) {
      final citation = latestAnswered.citations.first;
      leads.add(
        CompanionLead(
          id: 'answer:${latestAnswered.id}',
          title: '上一条回复有可核对来源',
          summary: latestAnswered.text,
          sourceLabel: 'Agent 回复 · ${citation.title}',
          evidenceLabel: citation.valid ? '引用仍然有效' : '来源已失效',
          updatedAt: latestAnswered.createdAt,
          statusLabel: citation.valid ? '可核对' : '需要重新核对',
          actions: citation.valid
              ? const [
                  CompanionLeadAction.viewEvidence,
                  CompanionLeadAction.continueWork,
                  CompanionLeadAction.defer,
                  CompanionLeadAction.close,
                ]
              : const [
                  CompanionLeadAction.continueWork,
                  CompanionLeadAction.defer,
                  CompanionLeadAction.close,
                ],
          sourceId: citation.valid ? citation.sourceId : null,
        ),
      );
    }
    if (leads.isEmpty && records.isNotEmpty) {
      final record = records.first;
      final summary = record.body.trim().replaceAll(RegExp(r'\s+'), ' ');
      leads.add(
        CompanionLead(
          id: 'record:${record.id}',
          title: '今天留下的内容可以回看',
          summary: summary.isEmpty
              ? '可以打开《${record.displayTitle}》继续回看。'
              : summary,
          sourceLabel: '本人记录 · ${record.displayTitle}',
          evidenceLabel: dateLabel(record.createdAt),
          updatedAt: record.createdAt,
          statusLabel: '可回看',
          actions: const [
            CompanionLeadAction.viewEvidence,
            CompanionLeadAction.capture,
            CompanionLeadAction.defer,
            CompanionLeadAction.close,
          ],
          sourceId: record.id,
        ),
      );
    } else if (leads.isEmpty && photos.isNotEmpty) {
      final photo = photos.first.photo;
      leads.add(
        CompanionLead(
          id: 'photo:${photo.id}',
          title: '有一张照片可以补充说明',
          summary: '照片先保留原件，可以从这里留下文字或语音。',
          sourceLabel: '相册照片',
          evidenceLabel: dateLabel(photo.capturedAt),
          updatedAt: photo.capturedAt,
          statusLabel: '待整理',
          actions: const [
            CompanionLeadAction.viewEvidence,
            CompanionLeadAction.capture,
            CompanionLeadAction.defer,
            CompanionLeadAction.close,
          ],
          photoId: photo.id,
        ),
      );
    }
    leads.sort((left, right) => right.updatedAt.compareTo(left.updatedAt));
    return leads.take(3).toList();
  }

  String _confirmationSummary(AgentToolConfirmation confirmation) =>
      switch (confirmation.toolName) {
        'create_task' => 'Agent 准备创建一个应用内任务。',
        'propose_memory' => 'Agent 准备提出一条记忆候选。',
        _ => 'Agent 请求执行一项需要确认的操作。',
      };

  String _toolLabel(String name) => switch (name) {
    'create_task' => '创建任务',
    'propose_memory' => '提出记忆',
    _ => name,
  };

  String _taskStatus(AgentTaskStatus status) => switch (status) {
    AgentTaskStatus.pending => '待执行',
    AgentTaskStatus.running => '执行中',
    AgentTaskStatus.waitingForUser => '等待你',
    AgentTaskStatus.paused => '已暂停',
    AgentTaskStatus.succeeded => '已完成',
    AgentTaskStatus.partiallyCompleted => '部分完成',
    AgentTaskStatus.failed => '失败',
    AgentTaskStatus.cancelled => '已取消',
  };
}
