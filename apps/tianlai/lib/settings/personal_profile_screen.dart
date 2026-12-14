import 'package:flutter/material.dart';

import '../records/personal_profile.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';

class PersonalProfileScreen extends StatefulWidget {
  const PersonalProfileScreen({super.key, required this.repository});
  final RecordRepository repository;

  @override
  State<PersonalProfileScreen> createState() => _PersonalProfileScreenState();
}

class _PersonalProfileScreenState extends State<PersonalProfileScreen> {
  final _form = GlobalKey<FormState>();
  late final _address = TextEditingController(
    text: widget.repository.profile.address,
  );
  late final _album = TextEditingController(
    text: widget.repository.profile.albumName,
  );
  late final _reader = TextEditingController(
    text: widget.repository.profile.readerName,
  );
  bool _saving = false;

  @override
  void dispose() {
    _address.dispose();
    _album.dispose();
    _reader.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.repository.saveProfile(
        PersonalProfile(
          address: _address.text,
          albumName: _album.text,
          readerName: _reader.text,
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('这次没有保存成功，请重试。')));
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
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: [
            _field(_address, '希望怎么称呼你', '不指定', '使用在线对话时，会把这个称呼提供给对话模型。'),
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
              '均可留空。清空后保存即可恢复默认名称。设置只保存在本机，不随备份转移。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    ),
  );
}
