import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Editors without autosave share the same back behavior for toolbar and
/// platform navigation. Successful writes pop their own route directly.
class TianlaiEditorScaffold extends StatefulWidget {
  const TianlaiEditorScaffold({
    super.key,
    required this.title,
    required this.body,
    required this.changed,
    required this.saving,
    required this.onSave,
    this.errorText,
    this.space = TianlaiVisualSpace.daylight,
    this.saveLabel = '保存',
  });

  final TianlaiVisualSpace space;
  final String title;
  final Widget body;
  final bool changed;
  final bool saving;
  final VoidCallback? onSave;
  final String saveLabel;
  final String? errorText;

  @override
  State<TianlaiEditorScaffold> createState() => _TianlaiEditorScaffoldState();
}

class _TianlaiEditorScaffoldState extends State<TianlaiEditorScaffold> {
  bool _confirming = false;

  Future<void> _back(bool didPop, Object? result) async {
    if (didPop || _confirming || widget.saving || !widget.changed) return;
    _confirming = true;
    try {
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: const Text('放弃这次修改？'),
          content: const Text('返回后，未保存的内容会丢失。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('放弃修改'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('继续编辑'),
            ),
          ],
        ),
      );
      if (discard == true &&
          mounted &&
          !widget.saving &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    } finally {
      _confirming = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final large = MediaQuery.textScalerOf(context).scale(16) > 21;
    return PopScope<Object?>(
      canPop: !widget.changed && !widget.saving,
      onPopInvokedWithResult: _back,
      child: TianlaiSpaceScaffold(
        space: widget.space,
        appBar: AppBar(
          centerTitle: widget.space != TianlaiVisualSpace.tool,
          toolbarHeight: large ? 104 : 64,
          title: Text(
            widget.title,
            style: widget.space == TianlaiVisualSpace.tool && !large
                ? Theme.of(context).textTheme.headlineLarge
                : null,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 16),
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: context.tianlai.accentText,
                  textStyle: Theme.of(context).textTheme.bodyLarge,
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                onPressed: widget.saving ? null : widget.onSave,
                child: widget.saving
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          semanticsLabel: '保存中',
                        ),
                      )
                    : Text(widget.saveLabel),
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.errorText case final message?)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: constraints.maxHeight * .4,
                    ),
                    child: SingleChildScrollView(
                      primary: false,
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          message,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ),
                  ),
                Expanded(child: widget.body),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
