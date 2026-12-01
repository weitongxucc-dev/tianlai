import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;

import 'audio_format.dart';
import 'music_library.dart';
import 'music_session.dart';
import 'song.dart';

class MusicSourcesScreen extends StatefulWidget {
  const MusicSourcesScreen({super.key, required this.session});
  final MusicSession session;
  @override
  State<MusicSourcesScreen> createState() => _MusicSourcesScreenState();
}

class _MusicSourcesScreenState extends State<MusicSourcesScreen> {
  final address = TextEditingController(),
      user = TextEditingController(),
      password = TextEditingController();
  List<Uri> songs = [];
  bool busy = false;
  String? status;
  Uri? connected;
  late Future<List<LocalSong>> _needsRelocation;
  File get config => File(
    path.join(widget.session.library.directory.path, 'webdav-address.txt'),
  );
  @override
  void initState() {
    super.initState();
    load();
    _needsRelocation = widget.session.library.songsNeedingRelocation();
  }

  Future<void> load() async {
    try {
      if (await config.exists()) {
        final saved = await config.readAsString();
        if (mounted && address.text.isEmpty) address.text = saved;
      }
    } on FileSystemException catch (e) {
      if (mounted) setState(() => status = e.message);
    }
  }

  @override
  void dispose() {
    address.dispose();
    user.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> run(Future<String> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = null;
    });
    try {
      final result = await action();
      if (mounted) {
        setState(() {
          status = result;
          _needsRelocation = widget.session.library.songsNeedingRelocation();
        });
      }
    } on MusicFailure catch (error) {
      if (mounted) setState(() => status = error.message);
    } catch (e) {
      if (mounted) {
        setState(
          () => status = e is SocketException ? '无法连接音乐来源' : e.toString(),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<HttpClientResponse> request(
    HttpClient client,
    String method,
    Uri url,
  ) async {
    final r = await client.openUrl(method, url);
    r.followRedirects = false;
    if (user.text.isNotEmpty) {
      r.headers.set(
        HttpHeaders.authorizationHeader,
        'Basic ${base64Encode(utf8.encode('${user.text}:${password.text}'))}',
      );
    }
    if (method == 'PROPFIND') {
      r.headers.set('Depth', '1');
      r.headers.contentType = ContentType('application', 'xml');
      r.write(
        '<D:propfind xmlns:D="DAV:"><D:prop><D:resourcetype/></D:prop></D:propfind>',
      );
    }
    final response = await r.close().timeout(const Duration(seconds: 25));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw FormatException('来源返回 HTTP ${response.statusCode}');
    }
    return response;
  }

  Future<String> connect() async {
    final url = Uri.tryParse(address.text.trim());
    if (url == null ||
        !url.isScheme('https') ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment) {
      throw const FormatException('请填写 HTTPS 的 WebDAV 目录地址，账号密码在下方填写。');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final response = await request(client, 'PROPFIND', url);
      final data = BytesBuilder();
      await for (final chunk in response.timeout(const Duration(seconds: 25))) {
        if (data.length + chunk.length > 4 * 1024 * 1024) {
          throw const FormatException('目录过大，请选择更小的文件夹');
        }
        data.add(chunk);
      }
      final refs = await const MethodChannel(
        'app.yanzhen.tianlai/music_sources',
      ).invokeListMethod<String>('hrefs', utf8.decode(data.takeBytes()));
      final base = url.path.endsWith('/')
          ? url
          : url.replace(path: '${url.path}/');
      final files = [for (final h in refs ?? <String>[]) base.resolve(h)]
          .where(
            (u) =>
                u.isScheme('https') &&
                u.origin == url.origin &&
                u.userInfo.isEmpty &&
                u.pathSegments.isNotEmpty &&
                supportedAudioExtensions.contains(
                  path.extension(u.pathSegments.last).toLowerCase(),
                ),
          )
          .toSet()
          .toList();
      await config.writeAsString(url.toString(), flush: true);
      if (mounted) {
        setState(() {
          connected = url;
          songs = files;
        });
      }
      return '找到 ${files.length} 首可导入曲目';
    } finally {
      client.close(force: true);
    }
  }

  Future<String> download(Uri url) async {
    if (connected?.origin != url.origin) throw const FormatException('请重新连接来源');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    final dir = await Directory.systemTemp.createTemp('tianlai-dav-');
    try {
      final response = await request(client, 'GET', url);
      final name = path.basename(url.pathSegments.last.replaceAll('\\', '/'));
      if (name.isEmpty || name == '.' || name == '..') {
        throw const FormatException('无效文件名');
      }
      final f = File(path.join(dir.path, name));
      final sink = f.openWrite();
      var bytes = 0;
      try {
        await for (final chunk in response.timeout(
          const Duration(seconds: 30),
        )) {
          bytes += chunk.length;
          if (bytes > MusicLibrary.maxImportBytes) {
            throw const FormatException('文件超出本机导入限制');
          }
          sink.add(chunk);
        }
      } finally {
        await sink.close();
      }
      await widget.session.importFiles([f]);
      return widget.session.failure ?? widget.session.message ?? '导入结束';
    } finally {
      client.close(force: true);
      await dir.delete(recursive: true);
    }
  }

  Future<String> scan() async {
    // 扫描目前使用文件系统路径，Android 的目录 URI 需要宿主提供读取适配。
    // ignore: deprecated_member_use
    final folder = await FilePicker.getDirectoryPath();
    if (folder == null) return '已取消';
    final files = <File>[];
    await for (final item in Directory(
      folder,
    ).list(recursive: true, followLinks: false)) {
      if (item is File &&
          supportedAudioExtensions.contains(
            path.extension(item.path).toLowerCase(),
          )) {
        files.add(item);
      }
    }
    if (files.isEmpty) return '这个目录中没有支持的音频文件';
    await widget.session.importFiles(files);
    return widget.session.failure ?? widget.session.message ?? '扫描结束';
  }

  Future<String> relocate(LocalSong song) async {
    final picked = await FilePicker.pickFile();
    if (picked == null || !mounted) return '已取消选择';
    final sourcePath = picked.path;
    if (sourcePath == null) {
      throw const MusicFailure('无法读取所选文件，请先保存到本机再选择');
    }
    final session = widget.session;
    final repaired = await session.library.relocateFile(
      song.reference.id,
      File(sourcePath),
      session.probe,
    );
    return repaired
        ? '已恢复《${song.reference.title}》的本机副本'
        : '《${song.reference.title}》的本机副本已完好';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('音乐来源与导入')),
    bottomNavigationBar: status == null && !busy
        ? null
        : SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (busy) const LinearProgressIndicator(),
                  if (status case final message?)
                    Semantics(liveRegion: true, child: Text(message)),
                ],
              ),
            ),
          ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('手机本地文件夹', style: Theme.of(context).textTheme.titleLarge),
          Text('${widget.session.songs.length} 首已导入'),
          OutlinedButton(
            onPressed: busy ? null : () => run(scan),
            child: const Text('扫描或选择本地目录'),
          ),
          const SizedBox(height: 20),
          Text(
            '家庭 NAS / WebDAV',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          TextField(
            controller: address,
            enabled: !busy,
            autocorrect: false,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'HTTPS 目录地址'),
            onChanged: (_) => setState(() {
              songs = [];
              connected = null;
            }),
          ),
          TextField(
            controller: user,
            enabled: !busy,
            decoration: const InputDecoration(labelText: '用户名（可选）'),
          ),
          TextField(
            controller: password,
            enabled: !busy,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: const InputDecoration(labelText: '密码（仅本次连接）'),
          ),
          FilledButton(
            onPressed: busy ? null : () => run(connect),
            child: const Text('连接并查看曲目'),
          ),
          for (final u in songs)
            ListTile(
              title: Text(u.pathSegments.last),
              trailing: const Icon(Icons.download),
              onTap: busy ? null : () => run(() => download(u)),
            ),
          const SizedBox(height: 20),
          FutureBuilder<List<LocalSong>>(
            future: _needsRelocation,
            builder: (context, snapshot) {
              final affected = snapshot.data;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    affected == null ? '需要处理' : '需要处理 (${affected.length})',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (snapshot.connectionState != ConnectionState.done)
                    const Text('正在检查本机音频副本')
                  else if (snapshot.hasError)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              _needsRelocation = widget.session.library
                                  .songsNeedingRelocation();
                            }),
                      child: const Text('检查失败，重试'),
                    )
                  else if (affected!.isEmpty)
                    const Text('暂无需要重新定位的曲目')
                  else
                    for (final song in affected)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(song.reference.title),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (song.reference.artist.isNotEmpty)
                              Text(song.reference.artist),
                            const Text('本机音频副本缺失或损坏。请选择这首歌的原文件。'),
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () => run(() => relocate(song)),
                              child: const Text('重新定位文件'),
                            ),
                          ],
                        ),
                      ),
                ],
              );
            },
          ),
        ],
      ),
    ),
  );
}
