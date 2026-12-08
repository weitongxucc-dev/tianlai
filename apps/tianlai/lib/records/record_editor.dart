import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../ui/app_theme.dart';
import '../ui/dialog_actions.dart';
import '../media/attachment_device.dart';
import '../media/attachment_store.dart';
import '../media/original_audio_player.dart';
import '../media/recording_store.dart';
import 'blue_hour.dart';
import 'record.dart';
import 'record_calendar.dart';
import 'record_detail.dart';
import 'record_repository.dart';

Future<RecordEntry?> openRecordEditor(
  BuildContext context,
  RecordRepository repository, {
  SongSnapshot? song,
  RecordEntry? parent,
  RecordEntry? entry,
  String? albumPhotoId,
  RecordDraft? recoveredDraft,
}) async {
  try {
    final scope =
        recoveredDraft?.scope ??
        (entry != null
            ? 'edit:${entry.id}'
            : parent != null
            ? 'append:${parent.id}'
            : albumPhotoId != null
            ? 'photo:$albumPhotoId'
            : 'new:${song?.id ?? 'independent'}');
    final existing = recoveredDraft ?? await repository.readDraft(scope);
    final draft =
        existing ??
        RecordDraft(
          id: const Uuid().v4(),
          scope: scope,
          kind: entry != null
              ? DraftKind.edit
              : parent != null
              ? DraftKind.append
              : DraftKind.create,
          entryId: entry?.id ?? const Uuid().v4(),
          targetId: entry?.id ?? parent?.id,
          baseRevision: entry?.revision,
          title: entry?.title ?? '',
          body: entry?.body ?? '',
          forXiaotong: entry?.forXiaotong ?? parent?.forXiaotong ?? true,
          allowAi: entry?.allowAi ?? parent?.allowAi ?? true,
          occurredAt: entry?.occurredAt ?? DateTime.now(),
          song: entry?.song ?? song,
          albumPhotoId:
              entry?.albumPhotoId ?? parent?.albumPhotoId ?? albumPhotoId,
        );
    if (!context.mounted) return null;
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    return await Navigator.of(context).push<RecordEntry>(
      MaterialPageRoute(
        builder: (_) => RecordEditor(
          repository: repository,
          initial: draft,
          recovered: existing != null,
        ),
      ),
    );
  } catch (error) {
    if (context.mounted) showFailure(context, error);
    return null;
  }
}

class RecordEditor extends StatefulWidget {
  const RecordEditor({
    super.key,
    required this.repository,
    required this.initial,
    required this.recovered,
  });
  final RecordRepository repository;
  final RecordDraft initial;
  final bool recovered;
  @override
  State<RecordEditor> createState() => _RecordEditorState();
}

class _RecordEditorState extends State<RecordEditor> {
  late final TextEditingController _title;
  late final TextEditingController _body;
  final TextEditingController _link = TextEditingController();
  late RecordDraft _draft;
  Future<void> _draftWrites = Future.value();
  Object? _draftError;
  int _pendingWrites = 0;
  bool _saving = false;
  bool _discarding = false;
  bool _hasAudio = false;
  bool _hasAttachment = false;
  bool _attachmentBusy = false;
  late Future<List<RecordingDraft>> _originals;
  late Future<List<MediaAttachment>> _attachments;

  @override
  void initState() {
    super.initState();
    _draft = widget.initial;
    _title = TextEditingController(text: _draft.title)..addListener(_changed);
    _body = TextEditingController(text: _draft.body)..addListener(_changed);
    _hasAudio = _draft.recordingIds.isNotEmpty;
    _hasAttachment = _draft.attachmentIds.isNotEmpty;
    _originals = _hasAudio
        ? Future.wait(_draft.recordingIds.map(widget.repository.recordings.get))
        : widget.repository.recordings.forEntry(_draft.entryId);
    _originals.then(
      (items) {
        if (mounted && items.isNotEmpty) setState(() => _hasAudio = true);
      },
      onError: (Object error) {
        if (mounted) setState(() => _draftError = '原音读取失败：$error');
      },
    );
    _attachments = _loadAttachments();
    _attachments.then(
      (items) {
        if (mounted && items.isNotEmpty) setState(() => _hasAttachment = true);
      },
      onError: (Object error) {
        if (mounted) setState(() => _draftError = '附件读取失败：$error');
      },
    );
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _link.dispose();
    super.dispose();
  }

  void _changed() {
    _draft = _draft.withContent(
      title: _title.text,
      body: _body.text,
      forXiaotong: _draft.forXiaotong,
      allowAi: _draft.allowAi,
      occurredAt: _draft.occurredAt,
    );
    _persistDraft();
  }

  void _persistDraft() {
    final snapshot = _draft;
    setState(() => _pendingWrites++);
    _draftWrites = _draftWrites.then((_) async {
      try {
        await widget.repository.saveDraft(snapshot);
        _draftError = null;
      } catch (error) {
        _draftError = error;
      } finally {
        _pendingWrites--;
        if (mounted) setState(() {});
      }
    });
  }

  Future<void> _save() async {
    if (_saving ||
        (_body.text.trim().isEmpty && !_hasAudio && !_hasAttachment)) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      await _draftWrites;
      final result = await widget.repository.save(_draft);
      if (!mounted) return;
      Navigator.of(context).pop(result);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已保存在本机'),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(16, 0, 16, 96),
        ),
      );
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<List<MediaAttachment>> _loadAttachments() async {
    final pendingIds = _draft.attachmentIds;
    final existing = _draft.kind == DraftKind.edit
        ? await widget.repository.attachments.forEntry(_draft.entryId)
        : <MediaAttachment>[];
    return [
      ...existing,
      ...await widget.repository.attachments.forIds(pendingIds),
    ];
  }

  void _includeAttachment(MediaAttachment saved) {
    if (!mounted) return;
    _draft = _draft.withAttachments([..._draft.attachmentIds, saved.id]);
    _hasAttachment = true;
    _attachments = _loadAttachments();
    _persistDraft();
  }

  Future<void> _addAttachment(AttachmentKind kind) async {
    if (_attachmentBusy) return;
    setState(() => _attachmentBusy = true);
    try {
      final picked = await AttachmentDevice.pick(kind);
      if (picked == null || !mounted) return;
      final saved = await widget.repository.attachments.registerCopied(
        id: picked.id,
        filePath: picked.path,
        kind: picked.kind,
        mime: picked.mime,
        displayName: picked.displayName,
        width: picked.width,
        height: picked.height,
        durationMs: picked.durationMs,
      );
      _includeAttachment(saved);
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _attachmentBusy = false);
    }
  }

  Future<void> _addLink() async {
    if (_attachmentBusy) return;
    _link.clear();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加链接'),
        content: TextField(
          controller: _link,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'https://…'),
        ),
        actions: [
          DialogCancelButton(onPressed: () => Navigator.pop(context)),
          FilledButton(
            onPressed: () => Navigator.pop(context, _link.text),
            child: const Text('添加'),
          ),
        ],
      ),
    );
    if (value == null || !mounted) return;
    setState(() => _attachmentBusy = true);
    try {
      final saved = await widget.repository.attachments.addLink(value);
      _includeAttachment(saved);
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _attachmentBusy = false);
    }
  }

  Future<void> _back() async {
    await _draftWrites;
    if (!mounted) return;
    if (_draftError != null) {
      showFailure(context, '草稿未写入，请重试保存后再离开。$_draftError');
      return;
    }
    Navigator.of(context).pop();
  }

  Future<void> _discard() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('丢弃这份草稿？'),
        content: const Text('只移除编辑草稿；已录原音仍可从原音草稿找回。'),
        actions: [
          DialogCancelButton(
            onPressed: () => Navigator.pop(context, false),
            label: '继续写',
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('丢弃草稿'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _discarding = true);
    try {
      await _draftWrites;
      await widget.repository.discardDraft(_draft.id);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _discarding = false);
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _draft.occurredAt,
      firstDate: DateTime(1900),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    _draft = _draft.withContent(
      title: _title.text,
      body: _body.text,
      forXiaotong: _draft.forXiaotong,
      allowAi: _draft.allowAi,
      occurredAt: picked,
    );
    _persistDraft();
  }

  void _policy({bool? forXiaotong, bool? allowAi}) {
    _draft = _draft.withContent(
      title: _title.text,
      body: _body.text,
      forXiaotong: forXiaotong ?? _draft.forXiaotong,
      allowAi: allowAi ?? _draft.allowAi,
      occurredAt: _draft.occurredAt,
    );
    _persistDraft();
  }

  int _tab = 0;
  DateTime? _browseDay;
  Future<void> _browseDate() async {
    final result = await showRecordCalendar(
      context,
      repository: widget.repository,
      initialMonth: _browseDay ?? DateTime.now(),
      selectedDate: _browseDay,
    );
    if (result != null && mounted) setState(() => _browseDay = result.date);
  }

  Widget _browse() {
    if (_tab == 2)
      return FutureBuilder(
        future: widget.repository.listDrafts(),
        builder: (context, s) {
          if (s.hasError)
            return LoadFailure(error: s.error!, onRetry: () => setState(() {}));
          if (!s.hasData)
            return const Center(child: CircularProgressIndicator());
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (s.requireData.isEmpty) const Text('还没有未完成的草稿。'),
              for (final d in s.requireData)
                ListTile(
                  title: Text(
                    d.title.isNotEmpty
                        ? d.title
                        : d.body.trim().isEmpty
                        ? '未命名草稿'
                        : d.body,
                    maxLines: 2,
                  ),
                  onTap: () async {
                    if (d.id == _draft.id) {
                      setState(() => _tab = 0);
                      return;
                    }
                    await openRecordEditor(
                      context,
                      widget.repository,
                      recoveredDraft: d,
                    );
                    if (mounted) setState(() {});
                  },
                ),
            ],
          );
        },
      );
    return FutureBuilder(
      future: widget.repository.list(
        date: _tab == 1 ? _browseDay : null,
        category: _tab == 3 ? '留给小桐' : '全部',
      ),
      builder: (context, s) {
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (_tab == 1)
              OutlinedButton(
                onPressed: _browseDate,
                child: Text(
                  _browseDay == null ? '选择日期' : dateLabel(_browseDay!),
                ),
              ),
            if (s.hasError)
              Text('读取失败：${s.error}')
            else if (!s.hasData)
              const LinearProgressIndicator()
            else if (s.requireData.isEmpty)
              Text(_tab == 1 ? '这一天还没有记录' : '还没有标记给小桐的记录')
            else
              for (final e in s.requireData)
                ListTile(
                  title: Text(e.displayTitle),
                  subtitle: Text(dateLabel(e.createdAt)),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RecordDetail(
                        repository: widget.repository,
                        entryId: e.id,
                      ),
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return recordsBlueHourPage(context, _buildScaffold(context));
  }

  Widget _buildScaffold(BuildContext context) {
    final busy = _saving || _discarding || _attachmentBusy;
    return PopScope(
      canPop: !busy && _draftError == null && _pendingWrites == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !busy) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: busy ? null : _back,
            tooltip: '返回并保留草稿',
            icon: const Icon(Icons.arrow_back),
          ),
          title: Text(switch (_draft.kind) {
            DraftKind.create => '新建记录',
            DraftKind.append => '继续补充',
            DraftKind.edit => '编辑记录',
          }),
          bottom:
              _draft.kind == DraftKind.create &&
                  widget.initial.albumPhotoId == null
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(50),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final (index, label) in [
                          '新记录',
                          '日历回溯',
                          '草稿箱',
                          '已标记',
                        ].indexed)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: ChoiceChip(
                              label: Text(label),
                              selected: _tab == index,
                              onSelected: busy
                                  ? null
                                  : (_) => setState(() => _tab = index),
                            ),
                          ),
                      ],
                    ),
                  ),
                )
              : null,
          actions: [
            IconButton(
              onPressed:
                  busy ||
                      _tab != 0 ||
                      (_body.text.trim().isEmpty &&
                          !_hasAudio &&
                          !_hasAttachment)
                  ? null
                  : _save,
              tooltip: '保存记录',
              icon: _saving
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.check, color: context.tianlai.accentText),
            ),
          ],
        ),
        body: SafeArea(
          child: _tab != 0
              ? _browse()
              : AbsorbPointer(
                  absorbing: busy,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
                    children: [
                      if (_draftError != null ||
                          _pendingWrites > 0 ||
                          widget.recovered) ...[
                        Text(
                          _draftError != null
                              ? '草稿保存失败：$_draftError'
                              : _pendingWrites > 0
                              ? '正在保存草稿…'
                              : '已恢复草稿',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 20),
                      ] else
                        const SizedBox(height: 8),
                      FutureBuilder<List<RecordingDraft>>(
                        future: _originals,
                        builder: (context, snapshot) => Column(
                          children: [
                            for (final original
                                in snapshot.data ?? <RecordingDraft>[])
                              OriginalAudioPlayer(
                                key: ValueKey(original.id),
                                recording: original,
                              ),
                            if (snapshot.hasError)
                              Text('原音读取失败：${snapshot.error}'),
                          ],
                        ),
                      ),
                      FutureBuilder<List<MediaAttachment>>(
                        future: _attachments,
                        builder: (context, snapshot) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final attachment
                                in snapshot.data ?? <MediaAttachment>[])
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(switch (attachment.kind) {
                                  AttachmentKind.image => Icons.image_outlined,
                                  AttachmentKind.video => Icons.movie_outlined,
                                  AttachmentKind.audio =>
                                    Icons.audiotrack_outlined,
                                  AttachmentKind.file =>
                                    Icons.insert_drive_file_outlined,
                                  AttachmentKind.link => Icons.link,
                                }),
                                title: Text(
                                  attachment.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(switch (attachment.kind) {
                                  AttachmentKind.link => '链接',
                                  AttachmentKind.image =>
                                    attachment.width > 0 &&
                                            attachment.height > 0
                                        ? '${attachment.width} × ${attachment.height}'
                                        : '照片',
                                  AttachmentKind.video =>
                                    attachment.width > 0 &&
                                            attachment.height > 0
                                        ? '视频 · ${attachment.width} × ${attachment.height}'
                                        : '视频',
                                  AttachmentKind.audio => '音频',
                                  AttachmentKind.file => '文件',
                                }),
                                onTap: () async {
                                  final messenger = ScaffoldMessenger.of(
                                    context,
                                  );
                                  try {
                                    await AttachmentDevice.open(attachment);
                                  } catch (error) {
                                    if (!mounted) return;
                                    messenger.showSnackBar(
                                      SnackBar(content: Text('未能完成：$error')),
                                    );
                                  }
                                },
                              ),
                            Wrap(
                              spacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  key: const Key('add-image-attachment'),
                                  onPressed: _attachmentBusy
                                      ? null
                                      : () => _addAttachment(
                                          AttachmentKind.image,
                                        ),
                                  icon: const Icon(Icons.photo_outlined),
                                  label: const Text('照片'),
                                ),
                                OutlinedButton.icon(
                                  key: const Key('add-video-attachment'),
                                  onPressed: _attachmentBusy
                                      ? null
                                      : () => _addAttachment(
                                          AttachmentKind.video,
                                        ),
                                  icon: const Icon(Icons.videocam_outlined),
                                  label: const Text('视频'),
                                ),
                                OutlinedButton.icon(
                                  key: const Key('add-link-attachment'),
                                  onPressed: _attachmentBusy ? null : _addLink,
                                  icon: const Icon(Icons.link),
                                  label: const Text('链接'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (_draft.kind != DraftKind.append)
                        TextField(
                          key: const Key('record-title'),
                          controller: _title,
                          style: Theme.of(context).textTheme.headlineSmall,
                          maxLines: null,
                          decoration: const InputDecoration(
                            hintText: '标题',
                            filled: false,
                            contentPadding: EdgeInsets.zero,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                        ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('record-body'),
                        controller: _body,
                        minLines: 9,
                        maxLines: null,
                        style: Theme.of(context).textTheme.bodyLarge,
                        keyboardType: TextInputType.multiline,
                        decoration: InputDecoration(
                          hintText: _draft.kind == DraftKind.append
                              ? '继续写下后来想到的…'
                              : '今天，有什么想留下来？',
                          filled: false,
                          contentPadding: EdgeInsets.zero,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                        ),
                      ),
                      const SizedBox(height: 24),
                      if (_draft.song case final song?)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Row(
                            children: [
                              Icon(
                                Icons.music_note_outlined,
                                size: 18,
                                color: context.tianlai.muted,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  song.artist.isEmpty
                                      ? song.title
                                      : '${song.title} · ${song.artist}',
                                  style: TextStyle(
                                    color: context.tianlai.muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (_draft.kind != DraftKind.append)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('发生日期'),
                          subtitle: Text(dateLabel(_draft.occurredAt)),
                          trailing: const Icon(
                            Icons.calendar_today_outlined,
                            size: 20,
                          ),
                          onTap: _pickDate,
                        ),
                      const Divider(height: 28),
                      SwitchListTile.adaptive(
                        key: const Key('future-policy'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('留给小桐'),
                        value: _draft.forXiaotong,
                        onChanged: (value) => _policy(forXiaotong: value),
                      ),
                      SwitchListTile.adaptive(
                        key: const Key('ai-policy'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('供 AI 参考'),
                        value: _draft.allowAi,
                        onChanged: (value) => _policy(allowAi: value),
                      ),
                      const SizedBox(height: 16),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: busy ? null : _discard,
                          child: Text(
                            '丢弃这份草稿',
                            style: TextStyle(color: context.tianlai.accentText),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
