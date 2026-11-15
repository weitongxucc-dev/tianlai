import 'package:flutter/services.dart';

import '../media/attachment_device.dart';
import '../media/attachment_store.dart';

/// 饮食照片的选取结果。
///
/// [photo] 为 null 表示用户取消（或没有取到照片）；[note] 是降级说明，
/// 例如「没有相机权限，改成从相册选一张」；[error] 是可操作的失败说明。
class DietPhotoPick {
  const DietPhotoPick({this.photo, this.note, this.error});

  final MediaAttachment? photo;
  final String? note;
  final String? error;
}

/// 拍照优先，拍不了就退回系统选图。
///
/// 相机与选图都走既有的 `app.yanzhen.tianlai/attachments` 通道：
/// 原生侧已经把照片复制进应用私有目录并用唯一 ID 命名，Dart 侧不再写文件；
/// 重复内容由 `LifeStore.keepPhoto` 按 sha256 去重。
Future<DietPhotoPick> pickDietPhoto() async {
  try {
    final captured = await _capture();
    return DietPhotoPick(photo: captured);
  } on PlatformException catch (error) {
    if (error.code == 'permission' || error.code == 'no_camera') {
      return _fallback(error.code);
    }
    return DietPhotoPick(error: dietPhotoFailureMessage(error.code));
  } on MissingPluginException {
    // 没有原生通道（例如测试或非 Android 环境）时只用选图。
    return _fallback('unsupported');
  }
}

/// 相机的失败代码换成一句可操作的中文说明。
String dietPhotoFailureMessage(String code) => switch (code) {
  'permission' ||
  'denied' ||
  'camera_permission' => '没有相机权限：可以在系统设置里允许天籁之声使用相机，或者改成从相册里选一张。',
  'no_camera' => '这台设备没有可用的相机应用：改成从相册或文件里选一张。',
  'unsupported' => '这个文件不是可用的照片格式，换一张 JPG 或 PNG 试试。',
  'storage' => '手机空间不足：先清理一点空间，或者换一张小一点的照片。',
  'busy' => '上一次选择还没结束，稍等一下再试。',
  'copy_failed' => '照片保存失败，原来的照片没有被改动，请重试一次。',
  _ => '没能取到这张照片：可以重试，或者换一张。',
};

Future<DietPhotoPick> _fallback(String reason) async {
  final note = reason == 'permission'
      ? '没有相机权限：可以在系统设置里允许使用相机，或者改成从相册里选一张。'
      : '没有可用的相机：改成从相册或文件里选一张。';
  try {
    final picked = await AttachmentDevice.pick(AttachmentKind.image);
    return DietPhotoPick(photo: picked, note: note);
  } on PlatformException catch (error) {
    return DietPhotoPick(
      note: note,
      error: dietPhotoFailureMessage(error.code),
    );
  } on MissingPluginException {
    return DietPhotoPick(note: note, error: '当前设备打不开照片选择：可以先手填菜名和份量。');
  }
}

Future<MediaAttachment?> _capture() async {
  final value = await _channel.invokeMapMethod<Object?, Object?>('capture');
  if (value == null) return null;
  return MediaAttachment(
    id: value['id']! as String,
    kind: AttachmentKind.values.byName(value['kind']! as String),
    mime: value['mime']! as String,
    bytes: (value['bytes']! as num).toInt(),
    sha256: value['sha256']! as String,
    displayName: value['displayName']! as String,
    path: value['path']! as String,
    sourceUri: null,
    width: (value['width']! as num).toInt(),
    height: (value['height']! as num).toInt(),
    durationMs: (value['durationMs']! as num).toInt(),
  );
}

const _channel = MethodChannel('app.yanzhen.tianlai/attachments');
