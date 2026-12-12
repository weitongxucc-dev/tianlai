import 'dart:convert';

import 'package:flutter/material.dart';

import '../ui/app_theme.dart';

String decodeDocument(List<int> bytes) {
  if (bytes.length > 65536) throw const FormatException('文件超过 64 KB。');
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    throw const FormatException('请先把文件另存为 UTF-8 文本。');
  }
  if (RegExp(r'[\x00-\x08\x0b\x0e-\x1f]').hasMatch(text)) {
    throw const FormatException('文件包含非文本内容，请选择纯文本。');
  }
  if (text.trim().isEmpty) throw const FormatException('文件里没有文字。');
  return text;
}

class TextExcerpt extends StatefulWidget {
  const TextExcerpt(this.text, {super.key});
  final String text;

  @override
  State<TextExcerpt> createState() => _TextExcerptState();
}

class _TextExcerptState extends State<TextExcerpt> with WidgetsBindingObserver {
  late final document = TextEditingController(text: widget.text);
  final search = TextEditingController();
  final focus = FocusNode();
  bool missing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    focus.dispose();
    document.dispose();
    search.dispose();
    super.dispose();
  }

  void findNext() {
    final term = search.text.trim();
    if (term.isEmpty) return;
    final offset = document.selection.isValid ? document.selection.end : 0;
    var index = widget.text.indexOf(term, offset);
    if (index == -1) index = widget.text.indexOf(term);
    setState(() => missing = index == -1);
    if (missing) return;
    focus.requestFocus();
    document.selection = TextSelection(
      baseOffset: index,
      extentOffset: index + term.length,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      focus.context
          ?.findAncestorStateOfType<EditableTextState>()
          ?.bringIntoView(document.selection.extent);
    });
  }

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.tool,
    appBar: AppBar(title: const Text('摘录文字')),
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: search,
              onChanged: (_) {
                if (missing) setState(() => missing = false);
              },
              autocorrect: false,
              enableSuggestions: false,
              onSubmitted: (_) => findNext(),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: '在文中查找',
                errorText: missing ? '没有找到' : null,
                suffixIcon: IconButton(
                  tooltip: '查找下一处',
                  onPressed: findNext,
                  icon: const Icon(Icons.search),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: TextField(
                controller: document,
                focusNode: focus,
                readOnly: true,
                expands: true,
                maxLines: null,
                textAlignVertical: TextAlignVertical.top,
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  isCollapsed: true,
                ),
              ),
            ),
            const TianlaiRule(),
            ValueListenableBuilder(
              valueListenable: document,
              builder: (context, value, _) {
                final selected =
                    value.selection.isValid && !value.selection.isCollapsed;
                final excerpt =
                    (selected
                            ? value.selection.textInside(value.text)
                            : value.text)
                        .trim();
                final count = excerpt.characters.length;
                final ok = count > 0 && count <= 500 && !missing;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 8),
                    Text(selected ? '已选 $count 字，最多 500 字' : '长按选取文字，最多 500 字'),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: ok
                          ? () => Navigator.pop(context, excerpt)
                          : null,
                      child: Text(
                        selected
                            ? '核对选段'
                            : count > 500
                            ? '请先选段'
                            : '核对全文',
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    ),
  );
}
