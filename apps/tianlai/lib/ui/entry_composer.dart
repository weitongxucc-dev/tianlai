import 'package:flutter/material.dart';
import '../records/record.dart';
import '../records/record_repository.dart';
import 'package:uuid/uuid.dart';
import 'app_theme.dart';
import 'acoustic_icon.dart';

/// Short additions share the same repository commit as the full editor.
class EntryComposer extends StatefulWidget {
  const EntryComposer({
    super.key,
    required this.repository,
    this.parent,
    this.photoId,
    required this.voice,
    required this.editor,
    required this.editorKey,
    required this.voiceKey,
    required this.onSaved,
  }) : assert((parent == null) != (photoId == null));
  final RecordRepository repository;
  final RecordEntry? parent;
  final String? photoId;
  final VoidCallback voice, editor, onSaved;
  final Key editorKey, voiceKey;
  @override
  State<EntryComposer> createState() => _EntryComposerState();
}

typedef _EntryTarget = ({
  RecordRepository repository,
  String? parentId,
  String? photoId,
});

class _EntryComposerState extends State<EntryComposer> {
  final _inputs = <_EntryTarget, TextEditingController>{};
  final _saving = <_EntryTarget>{};

  @override
  void dispose() {
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  Future<void> _submit(_EntryTarget target, TextEditingController input) async {
    final text = input.text;
    final body = text.trim();
    if (_saving.contains(target) || body.isEmpty) return;
    final parent = widget.parent;
    final onSaved = widget.onSaved;
    final id = const Uuid().v4();
    setState(() => _saving.add(target));
    try {
      await target.repository.save(
        RecordDraft(
          id: id,
          scope: 'addition:$id',
          kind: target.parentId == null ? DraftKind.create : DraftKind.append,
          entryId: const Uuid().v4(),
          targetId: target.parentId,
          albumPhotoId: target.photoId,
          baseRevision: null,
          occurredAt: DateTime.now(),
          body: body,
          forXiaotong: parent?.forXiaotong ?? false,
          allowAi: parent?.allowAi ?? false,
        ),
      );
      if (mounted) {
        if (input.text == text) input.clear();
        onSaved();
      }
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _saving.remove(target));
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = (
      repository: widget.repository,
      parentId: widget.parent?.id,
      photoId: widget.photoId,
    );
    final input = _inputs.putIfAbsent(target, TextEditingController.new);
    final saving = _saving.contains(target);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        child: Material(
          color: context.tianlai.surfaceRaised,
          shape: StadiumBorder(side: BorderSide(color: context.tianlai.line)),
          child: Row(
            children: [
              IconButton(
                key: widget.voiceKey,
                tooltip: '语音补充',
                onPressed: saving ? null : widget.voice,
                icon: const AcousticIcon(AcousticGlyph.voice),
              ),
              Expanded(
                child: TextField(
                  key: ValueKey(target),
                  controller: input,
                  enabled: !saving,
                  minLines: 1,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: widget.parent == null ? '给这张照片留句话' : '写下后来补充',
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
              IconButton(
                key: widget.editorKey,
                tooltip: '打开完整编辑器',
                onPressed: saving ? null : widget.editor,
                icon: const AcousticIcon(AcousticGlyph.record, size: 20),
              ),
              ValueListenableBuilder(
                valueListenable: input,
                builder: (context, value, _) => IconButton.filled(
                  tooltip: '发送补充',
                  onPressed: saving || value.text.trim().isEmpty
                      ? null
                      : () => _submit(target, input),
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}
