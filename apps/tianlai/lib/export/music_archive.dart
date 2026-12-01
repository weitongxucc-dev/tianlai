import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as paths;
import 'package:tianlai_music/tianlai_music.dart';

import '../records/record.dart';

typedef MusicArchiveFile = ({File file, String name, int bytes, String digest});

bool isMusicAsset(String name) => RegExp(
  r'^tianlai_music/(audio/[a-f0-9]{64}\.(mp3|flac|m4a|aac|alac|wav|ogg|opus)|covers/[a-f0-9]{64}\.(jpg|jpeg|png|webp))$',
).hasMatch(name);

Future<({Map<String, Object?>? index, List<MusicArchiveFile> files})>
collectMusic(Directory root, {required bool includeSongs}) async {
  final directory = Directory(paths.join(root.path, 'tianlai_music'));
  final index = File(paths.join(directory.path, 'library.json'));
  final files = <MusicArchiveFile>[];
  if (!await index.exists()) return (index: null, files: files);
  final library = LibrarySnapshot.fromJson(
    jsonDecode(await index.readAsString()) as Map<String, dynamic>,
  );
  final songs = <Map<String, Object?>>[];
  for (final song in library.songs) {
    final data = song.toJson();
    for (final name in [
      if (includeSongs) 'audio/${song.fileName}',
      if (song.coverFileName != null) 'covers/${song.coverFileName}',
    ]) {
      final file = File(paths.join(directory.path, name));
      if (!await file.exists()) {
        if (name.startsWith('audio/')) {
          throw const RecordConflict('所选原曲缺失，可改为仅备份歌曲引用。');
        }
        data['coverFileName'] = null;
        continue;
      }
      final bytes = await file.length();
      final digest = (await sha256.bind(file.openRead()).first).toString();
      if (name.startsWith('audio/') &&
          (bytes != song.bytes || digest != song.reference.id)) {
        throw const RecordConflict('本地原曲校验失败，请重新关联后再备份。');
      }
      files.add((
        file: file,
        name: 'tianlai_music/$name',
        bytes: bytes,
        digest: digest,
      ));
    }
    if (!includeSongs) data['preserveReference'] = true;
    songs.add(data);
  }
  return (index: {...library.toJson(), 'songs': songs}, files: files);
}

Future<LibrarySnapshot> combineMusic(
  File index,
  LibrarySnapshot incoming,
) async {
  if (!await index.exists()) return incoming;
  final local = LibrarySnapshot.fromJson(
    jsonDecode(await index.readAsString()) as Map<String, dynamic>,
  );
  if (local.songs.isEmpty && local.playlists.length == 1) return incoming;
  final songs = {for (final song in local.songs) song.reference.id: song};
  for (final song in incoming.songs) {
    final old = songs[song.reference.id];
    if (old != null &&
        jsonEncode(old.toJson()..remove('preserveReference')) !=
            jsonEncode(song.toJson()..remove('preserveReference'))) {
      throw const RecordConflict('同一首歌曲的资料不同，请先核对。');
    }
    songs.putIfAbsent(song.reference.id, () => song);
  }
  final lists = {for (final list in local.playlists) list.id: list};
  for (final list in incoming.playlists) {
    final old = lists[list.id];
    if (old != null && old.name != list.name) {
      throw const RecordConflict('同一歌单的名称不同，请先核对。');
    }
    lists[list.id] = old == null
        ? list
        : old.copyWith(songIds: {...old.songIds, ...list.songIds}.toList());
  }
  return local.copyWith(songs: songs.values, playlists: lists.values);
}
