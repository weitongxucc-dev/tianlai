import 'package:flutter/material.dart';

class AudioStopIssue {
  const AudioStopIssue(this.owner, this.message, this.confirmStop);
  final Object owner;
  final String message;
  final Future<void> Function() confirmStop;
}

class AudioStopRecovery {
  static final pending = ValueNotifier<AudioStopIssue?>(null);
  static final _issues = <AudioStopIssue>[];

  static void block(
    Object owner,
    String message,
    Future<void> Function() stop,
  ) {
    final issue = AudioStopIssue(owner, message, stop);
    final index = _issues.indexWhere((item) => identical(item.owner, owner));
    if (index < 0) {
      _issues.add(issue);
    } else {
      _issues[index] = issue;
    }
    pending.value = _issues.first;
  }

  static void clear(Object owner) {
    _issues.removeWhere((issue) => identical(issue.owner, owner));
    pending.value = _issues.firstOrNull;
  }
}

class AudioStopRecoveryNotice extends StatefulWidget {
  const AudioStopRecoveryNotice({super.key, required this.child});
  final Widget child;
  @override
  State<AudioStopRecoveryNotice> createState() =>
      _AudioStopRecoveryNoticeState();
}

class _AudioStopRecoveryNoticeState extends State<AudioStopRecoveryNotice> {
  bool _busy = false;

  Future<void> _confirm(AudioStopIssue issue) async {
    setState(() => _busy = true);
    try {
      await issue.confirmStop();
    } catch (_) {
      // A newer device status or a different pending owner takes precedence.
      if (!identical(AudioStopRecovery.pending.value, issue)) return;
      AudioStopRecovery.block(
        issue.owner,
        '还不能确认音频已停止，音乐会保持暂停。请再次确认停止。',
        issue.confirmStop,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AudioStopIssue?>(
    valueListenable: AudioStopRecovery.pending,
    builder: (context, issue, child) => Column(
      children: [
        if (issue != null)
          SafeArea(
            bottom: false,
            child: MaterialBanner(
              content: Text(issue.message),
              actions: [
                TextButton(
                  onPressed: _busy ? null : () => _confirm(issue),
                  child: Text(_busy ? '正在确认停止…' : '确认停止音频'),
                ),
              ],
            ),
          ),
        Expanded(child: widget.child),
      ],
    ),
  );
}
