import 'package:flutter/material.dart';

import '../records/personal_profile.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';
import 'profile_changes_screen.dart';

class PersonalProfileScreen extends StatefulWidget {
  const PersonalProfileScreen({super.key, required this.repository});
  final RecordRepository repository;

  @override
  State<PersonalProfileScreen> createState() => _PersonalProfileScreenState();
}

class _PersonalProfileScreenState extends State<PersonalProfileScreen> {
  final _form = GlobalKey<FormState>();
  final _addressFocus = FocusNode();
  late final _initial = widget.repository.profile;
  late final _address = TextEditingController(text: _initial.address);
  late final _album = TextEditingController(text: _initial.albumName);
  late final _reader = TextEditingController(text: _initial.readerName);
  late ReplyStyle _chatStyle = _initial.chatStyle;
  late ReplyStyle _recordStyle = _initial.recordStyle;
  bool _saving = false;

  @override
  void dispose() {
    _addressFocus.dispose();
    _address.dispose();
    _album.dispose();
    _reader.dispose();
    super.dispose();
  }

  Future<void> _history() async {
    final change = await Navigator.push<ProfileChange>(
      context,
      MaterialPageRoute(
        builder: (_) => ProfileChangesScreen(repository: widget.repository),
      ),
    );
    if (!mounted || change == null) return;
    if (change.field == ProfileField.address) {
      _addressFocus.requestFocus();
      return;
    }
    final style = ReplyStyle.values.byName(change.choice);
    setState(() {
      if (change.field == ProfileField.chatStyle) {
        _chatStyle = style;
      } else {
        _recordStyle = style;
      }
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已选好，点「保存」后生效。')));
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.repository.saveProfile(
        _initial.copyWith(
          address: _address.text,
          albumName: _album.text,
          readerName: _reader.text,
          chatStyle: _chatStyle,
          recordStyle: _recordStyle,
        ),
        expectedRevision: _initial.revision,
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      final message = error is ProfileChanged
          ? '设置已更新，请返回并重新打开此页核对。'
          : '这次没有保存成功，请重试。';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Widget _field(
    TextEditingController controller,
    String label,
    String hint,
    String help,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: TextFormField(
      controller: controller,
      focusNode: controller == _address ? _addressFocus : null,
      enabled: !_saving,
      validator: PersonalProfile.validationError,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        helperText: help,
        helperMaxLines: 4,
      ),
    ),
  );

  Widget _replyStyle(
    String label,
    ReplyStyle selected,
    ValueChanged<ReplyStyle> onChanged,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: Theme.of(context).textTheme.bodyMedium),
      const SizedBox(height: 6),
      SegmentedButton<ReplyStyle>(
        expandedInsets: EdgeInsets.zero,
        segments: const [
          ButtonSegment(value: ReplyStyle.automatic, label: Text('自动')),
          ButtonSegment(value: ReplyStyle.concise, label: Text('简短')),
          ButtonSegment(value: ReplyStyle.detailed, label: Text('详细')),
        ],
        selected: {selected},
        onSelectionChanged: _saving
            ? null
            : (values) => setState(() => onChanged(values.single)),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.daylight,
    appBar: AppBar(
      title: const Text('称呼与相册'),
      actions: [
        TextButton(onPressed: _saving ? null : _save, child: const Text('保存')),
      ],
    ),
    body: SafeArea(
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _field(_address, '希望怎么称呼你', '不指定', '在线聊天时，会把这个称呼发给对话服务。'),
              _field(
                _album,
                '相册名称',
                PersonalProfile.empty.albumTitle,
                '只在这份本机资料中显示。',
              ),
              _field(
                _reader,
                '未来读者的称呼',
                '不指定',
                '用于留存标记和阅读预览。改名不会改变私密设置，也不会分享任何内容。',
              ),
              Text(
                '以上三项均可留空。清空后保存即可恢复默认名称。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 24),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('回复详略', style: Theme.of(context).textTheme.titleMedium),
                  TextButton.icon(
                    onPressed: _saving ? null : _history,
                    icon: const Icon(Icons.history_rounded, size: 18),
                    label: const Text('调整记录'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '你点「保存」后才生效。选回「自动」并保存，即可撤回对应偏好。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              _replyStyle('日常对话', _chatStyle, (value) => _chatStyle = value),
              const SizedBox(height: 16),
              _replyStyle(
                '围绕指定记录聊天',
                _recordStyle,
                (value) => _recordStyle = value,
              ),
              const SizedBox(height: 16),
              Text(
                '设置只保存在这台手机上，不随备份转移。在线聊天时，只发送这类对话的回复偏好。可以查看的资料范围保持不变。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
