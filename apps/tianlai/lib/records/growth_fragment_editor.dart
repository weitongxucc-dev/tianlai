import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../ai/ai_config_device.dart';
import '../ai/ai_services.dart';
import '../ui/app_theme.dart';
import 'record.dart';
import 'record_repository.dart';

Future<RecordEntry?> openGrowthFragmentEditor(
  BuildContext context,
  RecordRepository repository, {
  SongSnapshot? song,
}) async {
  final scope = 'growth:${song?.id ?? 'independent'}';
  try {
    final recovered = await repository.readDraft(scope);
    final draft =
        recovered ??
        RecordDraft(
          id: const Uuid().v4(),
          scope: scope,
          kind: DraftKind.create,
          entryId: const Uuid().v4(),
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime.now(),
          song: song,
        );
    if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) {
      return null;
    }
    return Navigator.of(context).push<RecordEntry>(
      MaterialPageRoute(
        builder: (_) => GrowthFragmentEditor(
          repository: repository,
          initial: draft,
          recovered: recovered != null,
        ),
      ),
    );
  } catch (error) {
    if (context.mounted) showFailure(context, error);
    return null;
  }
}

class GrowthFragmentEditor extends StatefulWidget {
  const GrowthFragmentEditor({
    super.key,
    required this.repository,
    required this.initial,
    required this.recovered,
  });

  final RecordRepository repository;
  final RecordDraft initial;
  final bool recovered;

  @override
  State<GrowthFragmentEditor> createState() => _GrowthFragmentEditorState();
}

class _GrowthFragmentEditorState extends State<GrowthFragmentEditor> {
  late RecordDraft _draft;
  late final TextEditingController _title;
  late final TextEditingController _body;
  final _writing = FocusNode();
  final _scroll = ScrollController();
  bool _needsBody = false;
  Future<void> _draftWrites = Future.value();
  bool _generating = false;
  bool _saving = false;
  bool _updating = false;
  Object? _aiError;

  @override
  void initState() {
    super.initState();
    _draft = widget.initial;
    _title = TextEditingController(text: _draft.title)..addListener(_changed);
    _body = TextEditingController(text: _draft.body)..addListener(_changed);
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _writing.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (_updating) return;
    if (_body.text.trim().isNotEmpty) _needsBody = false;
    final suggestion = _body.text.trim() == _draft.body.trim()
        ? _draft.growthSuggestion
        : null;
    _draft = _draft
        .withContent(
          title: _title.text,
          body: _body.text,
          forXiaotong: _draft.forXiaotong,
          allowAi: _draft.allowAi,
          occurredAt: _draft.occurredAt,
        )
        .withGrowthSuggestion(
          suggestion,
          confirmed: suggestion != null && _draft.growthSuggestionConfirmed,
        );
    _persistDraft();
    if (mounted) setState(() {});
  }

  void _persistDraft() {
    final snapshot = _draft;
    _draftWrites = _draftWrites.then(
      (_) => widget.repository.saveDraft(snapshot),
    );
  }

  Future<void> _generate() async {
    final source = _body.text.trim();
    if (source.isEmpty || _generating) return;
    if (!_draft.allowAi) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已关闭 AI 参考，打开后才能生成整理建议。')));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _generating = true;
      _aiError = null;
    });
    try {
      final services = AiServices.fromConfig(await AiConfigDevice.read());
      final suggestion =
          await AiCoordinator(
            widget.repository,
            services: services,
          ).requestGrowthSuggestion(
            sourceText: source,
            song: _draft.song,
            occurredAt: _draft.occurredAt,
          );
      _updating = true;
      _title.text = suggestion.title;
      _updating = false;
      _draft = _draft
          .withContent(
            title: suggestion.title,
            body: _body.text,
            forXiaotong: _draft.forXiaotong,
            allowAi: _draft.allowAi,
            occurredAt: _draft.occurredAt,
          )
          .withGrowthSuggestion(suggestion);
      _persistDraft();
    } catch (error) {
      _aiError = error;
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  void _confirmSuggestion() {
    final suggestion = _draft.growthSuggestion;
    if (suggestion == null) return;
    _draft = _draft.withGrowthSuggestion(suggestion, confirmed: true);
    _persistDraft();
    setState(() {});
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_body.text.trim().isEmpty) {
      setState(() => _needsBody = true);
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _writing.requestFocus();
      return;
    }
    if (_draft.growthSuggestion != null && !_draft.growthSuggestionConfirmed) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先确认 AI 整理结果，再保存这个成长片段。')));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      await _draftWrites;
      final result = await widget.repository.save(_draft);
      if (mounted) Navigator.of(context).pop(result);
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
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
      occurredAt: DateTime(
        picked.year,
        picked.month,
        picked.day,
        _draft.occurredAt.hour,
        _draft.occurredAt.minute,
      ),
    );
    _persistDraft();
    setState(() {});
  }

  Future<void> _back() async {
    await _draftWrites;
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    appBar: AppBar(
      title: const Text('留下一个成长片段'),
      leading: IconButton(
        tooltip: '返回',
        icon: const Icon(Icons.arrow_back),
        onPressed: _back,
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? '保存中' : '保存'),
        ),
      ],
    ),
    body: ListView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
      children: [
        if (_draft.song case final song?) _songCard(song),
        if (_draft.song != null) const SizedBox(height: 18),
        TextField(
          controller: _title,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: '标题（可选）',
            hintText: '确认 AI 整理后也可以自己改标题',
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const Key('growth-body'),
          controller: _body,
          focusNode: _writing,
          style: Theme.of(context).textTheme.bodyLarge,
          minLines: 7,
          maxLines: 14,
          autofocus: _draft.body.isEmpty,
          decoration: InputDecoration(
            labelText: '写下这一刻',
            errorText: _needsBody ? '先写下一句话，再保存。' : null,
            hintText: '可以是一句话，也可以写下完整的经过。原话会一直保留。',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 16),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.calendar_today_outlined),
          title: const Text('发生时间'),
          subtitle: Text(dateLabel(_draft.occurredAt)),
          trailing: const Icon(Icons.chevron_right),
          onTap: _pickDate,
        ),
        const SizedBox(height: 12),
        TextButton.icon(
          style: TextButton.styleFrom(
            alignment: AlignmentDirectional.centerStart,
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          onPressed: _body.text.trim().isEmpty || _generating
              ? null
              : _generate,
          icon: _generating
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.auto_awesome_outlined),
          label: Text(_generating ? '正在整理' : '让 AI 整理标题和摘要'),
        ),
        if (_aiError != null) ...[
          const SizedBox(height: 10),
          Text(
            'AI 暂时没有生成结果。${_aiError!}',
            style: TextStyle(color: context.tianlai.accentText),
          ),
        ],
        if (_draft.growthSuggestion case final suggestion?) ...[
          const SizedBox(height: 20),
          _suggestionCard(suggestion),
        ],
      ],
    ),
  );

  Widget _songCard(SongSnapshot song) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: context.tianlai.surfaceRaised,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: context.tianlai.line.withValues(alpha: .7)),
    ),
    child: Row(
      children: [
        const Icon(Icons.music_note_outlined),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(song.label, style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _suggestionCard(GrowthFragmentSuggestion suggestion) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: context.tianlai.surfaceRaised,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: context.tianlai.line.withValues(alpha: .7)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('AI 整理建议', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 12),
        Text(suggestion.title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(suggestion.summary),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final keyword in suggestion.keywords)
              Chip(label: Text(keyword)),
          ],
        ),
        const SizedBox(height: 12),
        if (_draft.growthSuggestionConfirmed)
          const Row(
            children: [
              Icon(Icons.check_circle_outline, size: 18),
              SizedBox(width: 6),
              Text('已确认，保存后会加入成长记录。'),
            ],
          )
        else
          OutlinedButton.icon(
            onPressed: _confirmSuggestion,
            icon: const Icon(Icons.check),
            label: const Text('确认这份整理'),
          ),
      ],
    ),
  );
}
