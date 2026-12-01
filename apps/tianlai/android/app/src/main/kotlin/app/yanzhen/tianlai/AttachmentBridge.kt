package app.yanzhen.tianlai

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.database.Cursor
import android.graphics.BitmapFactory
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.net.Uri
import android.os.Build
import android.os.StatFs
import android.provider.MediaStore
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.Executors

class AttachmentBridge(private val activity: Activity) {
    private val executor = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null
    private var pendingMultiple: MethodChannel.Result? = null
    private var pendingKind: String? = null

    // 拍照：可能先等相机权限，再等相机 App 回传。
    private var cameraResult: MethodChannel.Result? = null
    private var cameraTarget: File? = null

    /** @return true 表示这个结果由附件通道处理。 */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode == CAMERA_REQUEST) {
            finishCamera(resultCode)
            return true
        }
        if (requestCode != REQUEST_CODE) return false
        val multiple = pendingMultiple
        if (multiple != null) {
            pendingMultiple = null
            val kind = pendingKind
            pendingKind = null
            finishMultiple(multiple, kind, resultCode, data)
            return true
        }
        val callback = pending ?: return false
        pending = null
        val kind = pendingKind
        pendingKind = null
        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null || kind == null) {
            callback.success(null)
            return true
        }
        executor.execute {
            try {
                val value =
                    if (kind == "audio-import") copyAudioImport(uri) else copy(uri, kind)
                activity.runOnUiThread { callback.success(value) }
            } catch (failure: AttachmentFailure) {
                activity.runOnUiThread { callback.error(failure.code, failure.message, null) }
            } catch (failure: Exception) {
                activity.runOnUiThread {
                    callback.error("copy_failed", failure.message ?: "附件复制失败", null)
                }
            }
        }
        return true
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pick" -> pick(call.argument<String>("kind"), result)
            "pickMultiple" -> pickMultiple(call.argument<String>("kind"), result)
            "pickAudio" -> pickAudio(result)
            "capture" -> capture(result)
            "open" -> open(call, result)
            else -> result.notImplemented()
        }
    }

    /**
     * 多选结果逐张复制：单张失败记录数量后继续，已经复制成功的照片照常返回。
     * 返回结构与单选的字段一致，Dart 侧再逐张走同一套原件登记。
     */
    private fun finishMultiple(
        callback: MethodChannel.Result,
        kind: String?,
        resultCode: Int,
        data: Intent?,
    ) {
        val uris = mutableListOf<Uri>()
        if (resultCode == Activity.RESULT_OK) {
            val clip = data?.clipData
            if (clip != null) {
                for (index in 0 until clip.itemCount) {
                    clip.getItemAt(index).uri?.let(uris::add)
                }
            }
            data?.data?.let(uris::add)
        }
        executor.execute {
            val items = mutableListOf<Map<String, Any>>()
            val messages = mutableListOf<String>()
            if (kind != null) {
                for (uri in uris.distinct()) {
                    try {
                        items.add(copy(uri, kind))
                    } catch (failure: AttachmentFailure) {
                        messages.add(failure.message ?: "附件复制失败")
                    } catch (failure: Exception) {
                        messages.add(failure.message ?: "附件复制失败")
                    }
                }
            }
            activity.runOnUiThread {
                callback.success(
                    mapOf(
                        "items" to items,
                        "failed" to messages.size,
                        "messages" to messages.take(3),
                    ),
                )
            }
        }
    }

    /// @return true 表示这次权限结果是相机请求的。
    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != CAMERA_PERMISSION_REQUEST) return false
        val callback = cameraResult ?: return true
        cameraResult = null
        val granted =
            grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        if (granted) launchCamera(callback)
        else callback.error("permission", "没有相机权限", null)
        return true
    }

    /**
     * 拍照：先确认相机权限，再让系统相机把原图写进应用私有目录。
     *
     * 输出文件由 FileProvider 授权给相机 App，文件名是唯一 ID，不覆盖既有文件；
     * 取消或失败都会删掉半成品。返回的字段与选图完全一致，Dart 侧统一处理去重。
     */
    private fun capture(result: MethodChannel.Result) {
        if (pending != null || pendingMultiple != null || cameraResult != null) {
            result.error("busy", "上一次选择还没结束", null)
            return
        }
        if (activity.checkSelfPermission(Manifest.permission.CAMERA) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            cameraResult = result
            activity.requestPermissions(arrayOf(Manifest.permission.CAMERA), CAMERA_PERMISSION_REQUEST)
            return
        }
        launchCamera(result)
    }

    private fun launchCamera(result: MethodChannel.Result) {
        val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE)
        if (intent.resolveActivity(activity.packageManager) == null) {
            result.error("no_camera", "设备上没有可用的相机应用", null)
            return
        }
        val directory = File(activity.filesDir, "media-originals/.camera")
        if (!directory.mkdirs() && !directory.isDirectory) {
            result.error("storage", "无法创建照片目录", null)
            return
        }
        val target = File(directory, "${UUID.randomUUID()}.jpg")
        val uri =
            try {
                FileProvider.getUriForFile(activity, "${activity.packageName}.fileprovider", target)
            } catch (failure: Exception) {
                result.error("storage", "无法准备拍照文件", null)
                return
            }
        intent.putExtra(MediaStore.EXTRA_OUTPUT, uri)
        intent.addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        cameraResult = result
        cameraTarget = target
        try {
            activity.startActivityForResult(intent, CAMERA_REQUEST)
        } catch (failure: Exception) {
            cameraResult = null
            cameraTarget = null
            target.delete()
            result.error("no_camera", "无法打开相机", null)
        }
    }

    private fun finishCamera(resultCode: Int) {
        val callback = cameraResult
        val target = cameraTarget
        cameraResult = null
        cameraTarget = null
        if (callback == null) return
        if (resultCode != Activity.RESULT_OK || target == null || !target.exists() ||
            target.length() == 0L
        ) {
            target?.delete()
            callback.success(null)
            return
        }
        executor.execute {
            try {
                val originals = File(activity.filesDir, "media-originals")
                val id = UUID.randomUUID().toString()
                val finalFile = File(originals, "$id.jpg")
                if (!target.renameTo(finalFile)) {
                    FileInputStream(target).use { input ->
                        FileOutputStream(finalFile).use { output -> input.copyTo(output) }
                    }
                    target.delete()
                }
                if (!finalFile.exists() || finalFile.length() == 0L) {
                    throw AttachmentFailure("copy_failed", "照片保存失败")
                }
                val mime = "image/jpeg"
                val metadata = metadata(finalFile, "image")
                if (!finalFile.setReadOnly()) {
                    throw AttachmentFailure("copy_failed", "无法锁定照片原件")
                }
                val value =
                    mapOf(
                        "id" to id,
                        "path" to finalFile.absolutePath,
                        "kind" to "image",
                        "mime" to mime,
                        "displayName" to "camera-$id.jpg",
                        "bytes" to finalFile.length(),
                        "sha256" to digest(finalFile),
                        "width" to metadata.first,
                        "height" to metadata.second,
                        "durationMs" to 0L,
                    )
                activity.runOnUiThread { callback.success(value) }
            } catch (failure: AttachmentFailure) {
                activity.runOnUiThread { callback.error(failure.code, failure.message, null) }
            } catch (failure: Exception) {
                activity.runOnUiThread {
                    callback.error("copy_failed", failure.message ?: "照片保存失败", null)
                }
            }
        }
    }

    private fun pick(kind: String?, result: MethodChannel.Result) {
        if (kind !in listOf("image", "video")) {
            result.error("unsupported", "附件类型不支持", null)
            return
        }
        if (pending != null || pendingMultiple != null) {
            result.error("busy", "附件选择尚未结束", null)
            return
        }
        pending = result
        pendingKind = kind
        launchPicker(kind, multiple = false, result)
    }

    private fun pickMultiple(kind: String?, result: MethodChannel.Result) {
        if (kind !in listOf("image", "video")) {
            result.error("unsupported", "附件类型不支持", null)
            return
        }
        if (pending != null || pendingMultiple != null) {
            result.error("busy", "附件选择尚未结束", null)
            return
        }
        pendingMultiple = result
        pendingKind = kind
        launchPicker(kind, multiple = true, result)
    }

    /**
     * 克隆素材导入：选音频，或选含声音的视频并抽出音轨。
     * 只复制到 voice/imports，不登记为附件原件；Dart 侧用完即删。
     */
    private fun pickAudio(result: MethodChannel.Result) {
        if (pending != null || pendingMultiple != null) {
            result.error("busy", "附件选择尚未结束", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
            .putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf("audio/mpeg", "audio/mp4", "audio/x-m4a", "audio/wav", "audio/x-wav", "video/*"),
            )
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        pending = result
        pendingKind = "audio-import"
        try {
            activity.startActivityForResult(intent, REQUEST_CODE)
        } catch (notFound: ActivityNotFoundException) {
            resetPending()
            result.error("no_picker", "设备上没有可用的文件选择器", null)
        } catch (failure: Exception) {
            resetPending()
            result.error("no_picker", failure.message ?: "无法打开文件选择器", null)
        }
    }

    private fun copyAudioImport(uri: Uri): Map<String, Any> {
        val resolver = activity.contentResolver
        val mime = resolver.getType(uri)?.lowercase() ?: ""
        val name = queryName(uri) ?: "音频"
        val directory = File(activity.filesDir, "voice/imports")
        if (!directory.mkdirs() && !directory.isDirectory) {
            throw AttachmentFailure("storage", "无法创建导入目录")
        }
        val id = UUID.randomUUID().toString()
        val target: File
        if (mime.startsWith("audio/")) {
            val extension = extensionFor(mime, name).lowercase()
            if (extension !in listOf(".mp3", ".m4a", ".wav")) {
                throw AttachmentFailure("unsupported", "只支持 mp3、m4a 或 wav 音频")
            }
            val copied = File(directory, "$id$extension")
            try {
                copyInto(uri, copied, CLONE_MAX_BYTES)
            } catch (failure: Exception) {
                copied.delete()
                throw failure
            }
            target = copied
        } else if (mime.startsWith("video/")) {
            val temporary = File(activity.cacheDir, "voice-source-$id")
            val extracted = File(directory, "$id.m4a")
            try {
                // 视频只作音轨来源，仍要挡住超大文件，避免把手机存储写满。
                copyInto(uri, temporary, MAX_BYTES)
                extractAudio(temporary, extracted)
            } catch (failure: Exception) {
                extracted.delete()
                throw failure
            } finally {
                temporary.delete()
            }
            target = extracted
        } else {
            throw AttachmentFailure("unsupported", "请选择音频或含声音的视频文件")
        }
        if (!target.exists() || target.length() == 0L) {
            target.delete()
            throw AttachmentFailure("copy_failed", "素材导入失败")
        }
        if (target.length() > CLONE_MAX_BYTES) {
            target.delete()
            throw AttachmentFailure("storage", "克隆素材超过 20MB，请换一段更短的录音")
        }
        val duration = metadata(target, "audio").third
        return mapOf(
            "path" to target.absolutePath,
            "mime" to (if (mime.startsWith("video/")) "audio/mp4" else mime),
            "displayName" to name,
            "bytes" to target.length(),
            "durationMs" to duration,
        )
    }

    private fun copyInto(uri: Uri, target: File, maxBytes: Long) {
        activity.contentResolver.openInputStream(uri)?.use { input ->
            FileOutputStream(target).use { output ->
                val buffer = ByteArray(256 * 1024)
                var total = 0L
                while (true) {
                    val read = input.read(buffer)
                    if (read < 0) break
                    total += read
                    if (total > maxBytes) {
                        throw AttachmentFailure(
                            "storage",
                            if (maxBytes == CLONE_MAX_BYTES) "克隆素材超过 20MB，请换一段更短的录音"
                            else "文件超过 ${maxBytes / 1024 / 1024}MB，请换一个更小的文件",
                        )
                    }
                    output.write(buffer, 0, read)
                }
                output.fd.sync()
            }
        } ?: throw AttachmentFailure("copy_failed", "无法读取所选文件")
    }

    /** 用系统 MediaExtractor/MediaMuxer 抽出第一条音轨，不重新编码。 */
    private fun extractAudio(source: File, target: File) {
        val extractor = MediaExtractor()
        val muxer = MediaMuxer(target.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        try {
            extractor.setDataSource(source.path)
            var track = -1
            var format: MediaFormat? = null
            for (index in 0 until extractor.trackCount) {
                val candidate = extractor.getTrackFormat(index)
                val trackMime = candidate.getString(MediaFormat.KEY_MIME) ?: continue
                if (trackMime.startsWith("audio/")) {
                    track = index
                    format = candidate
                    break
                }
            }
            if (track < 0 || format == null) {
                throw AttachmentFailure("no_audio", "这个文件没有音轨，请换一个文件")
            }
            extractor.selectTrack(track)
            val outputTrack = muxer.addTrack(format)
            muxer.start()
            val buffer = ByteBuffer.allocate(256 * 1024)
            val info = MediaCodec.BufferInfo()
            while (true) {
                val size = extractor.readSampleData(buffer, 0)
                if (size < 0) break
                info.offset = 0
                info.size = size
                info.presentationTimeUs = extractor.sampleTime
                info.flags = extractor.sampleFlags
                muxer.writeSampleData(outputTrack, buffer, info)
                extractor.advance()
            }
        } catch (failure: AttachmentFailure) {
            throw failure
        } catch (failure: Exception) {
            throw AttachmentFailure("no_audio", "无法从视频中提取声音：${failure.message}")
        } finally {
            try {
                muxer.stop()
            } catch (_: Exception) {
                // 没有写入样本时 stop 会抛错；文件仍会被上层长度检查拦下。
            }
            muxer.release()
            extractor.release()
        }
    }

    /**
     * 图片与视频交给相册类选择器，按可用性依次尝试：
     * Android 13+ 用系统照片选择器；旧设备用相册应用的 ACTION_PICK（直接展示
     * 相册网格，小米 8 的 DocumentsUI 切到图片页会整页退出，不能作图片入口）；
     * 文档 UI 只作最终兜底。不用 resolveActivity 过滤——API 30+ 的包可见性会
     * 把可用选择器误判为不可用，这里以实际启动结果为准。
     */
    private fun launchPicker(kind: String?, multiple: Boolean, result: MethodChannel.Result) {
        val type = if (kind == "image") "image/*" else "video/*"
        val candidates = mutableListOf<Intent>()
        if (Build.VERSION.SDK_INT >= 33) {
            candidates.add(Intent(MediaStore.ACTION_PICK_IMAGES).setType(type))
        }
        val collection =
            if (kind == "image") MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            else MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        candidates.add(Intent(Intent.ACTION_PICK, collection))
        candidates.add(
            Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType(type),
        )
        for (intent in candidates) {
            if (multiple) intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            try {
                activity.startActivityForResult(intent, REQUEST_CODE)
                return
            } catch (notFound: ActivityNotFoundException) {
                continue
            } catch (failure: Exception) {
                resetPending()
                result.error("no_picker", failure.message ?: "无法打开照片选择器", null)
                return
            }
        }
        resetPending()
        result.error("no_picker", "设备上没有可用的照片选择器", null)
    }

    private fun resetPending() {
        pending = null
        pendingMultiple = null
        pendingKind = null
    }

    private fun open(call: MethodCall, result: MethodChannel.Result) {
        try {
            val kind = call.argument<String>("kind") ?: throw AttachmentFailure("open_failed", "缺少附件类型")
            val mime = call.argument<String>("mime") ?: "*/*"
            val intent = if (kind == "link") {
                Intent(Intent.ACTION_VIEW, Uri.parse(call.argument<String>("uri")))
            } else {
                val file = File(call.argument<String>("path") ?: "")
                val uri = FileProvider.getUriForFile(
                    activity,
                    "${activity.packageName}.fileprovider",
                    file,
                )
                Intent(Intent.ACTION_VIEW, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }.setType(mime)
            activity.startActivity(Intent.createChooser(intent, "打开附件"))
            result.success(true)
        } catch (failure: AttachmentFailure) {
            result.error(failure.code, failure.message, null)
        } catch (failure: Exception) {
            result.error("open_failed", failure.message ?: "没有可用的打开方式", null)
        }
    }

    /** 系统分享的文件：按实际 MIME 决定种类，复制进同一 media-originals 目录。 */
    fun copyShared(uri: Uri): Map<String, Any> {
        val mime = activity.contentResolver.getType(uri)?.lowercase()
            ?: throw AttachmentFailure("unsupported", "无法识别分享文件类型")
        val kind = when {
            mime.startsWith("image/") -> "image"
            mime.startsWith("video/") -> "video"
            mime.startsWith("audio/") -> "audio"
            mime.startsWith("application/") -> "file"
            else -> throw AttachmentFailure("unsupported", "暂不支持这类分享内容")
        }
        return copy(uri, kind, mime)
    }

    private fun copy(uri: Uri, kind: String, resolvedMime: String? = null): Map<String, Any> {
        val resolver = activity.contentResolver
        val mime = resolvedMime ?: resolver.getType(uri)?.lowercase()
            ?: throw AttachmentFailure("unsupported", "无法识别附件类型")
        if (!matches(kind, mime)) {
            throw AttachmentFailure("unsupported", "所选附件类型与入口不匹配")
        }
        val size = querySize(uri)
        val available = StatFs(activity.filesDir.path).availableBytes
        if (size != null && (size > MAX_BYTES || size > available - SAFETY_BYTES)) {
            throw AttachmentFailure("storage", "存储空间不足，草稿已保留")
        }
        val name = queryName(uri) ?: "附件"
        val extension = extensionFor(mime, name)
        val id = UUID.randomUUID().toString()
        val directory = File(activity.filesDir, "media-originals")
        if (!directory.mkdirs() && !directory.isDirectory) {
            throw AttachmentFailure("storage", "无法创建附件目录，草稿已保留")
        }
        val target = File(directory, "$id$extension")
        try {
            resolver.openInputStream(uri)?.use { input ->
                FileOutputStream(target).use { output ->
                    input.copyTo(output)
                    output.fd.sync()
                }
            } ?: throw AttachmentFailure("copy_failed", "无法读取所选附件，草稿已保留")
            if (target.length() > MAX_BYTES) {
                throw AttachmentFailure("storage", "复制后存储空间不足，草稿已保留")
            }
            val metadata = metadata(target, kind)
            if (!target.setReadOnly()) {
                throw AttachmentFailure("copy_failed", "无法锁定附件原件，草稿已保留")
            }
            return mapOf(
                "id" to id,
                "path" to target.absolutePath,
                "kind" to kind,
                "mime" to mime,
                "displayName" to name,
                "bytes" to target.length(),
                "sha256" to digest(target),
                "width" to metadata.first,
                "height" to metadata.second,
                "capturedDate" to (if (kind == "image" && android.os.Build.VERSION.SDK_INT >= 24) {
                    try { android.media.ExifInterface(target.path).getAttribute("DateTimeOriginal")?.take(10)?.replace(':', '-') }
                    catch (_: IOException) { null }
                } else null).orEmpty(),
                "durationMs" to metadata.third,
            )
        } catch (failure: AttachmentFailure) {
            target.delete()
            throw failure
        } catch (failure: IOException) {
            target.delete()
            val code = if (StatFs(activity.filesDir.path).availableBytes < SAFETY_BYTES) {
                "storage"
            } else {
                "copy_failed"
            }
            throw AttachmentFailure(code, failure.message ?: "附件复制失败，草稿已保留")
        } catch (failure: Exception) {
            target.delete()
            throw AttachmentFailure("copy_failed", failure.message ?: "附件复制失败，草稿已保留")
        }
    }

    private fun metadata(file: File, kind: String): Triple<Int, Int, Long> {
        if (kind == "image") {
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.path, options)
            if (options.outWidth <= 0 || options.outHeight <= 0) {
                throw AttachmentFailure("unsupported", "图片原件无法读取，草稿已保留")
            }
            return Triple(options.outWidth, options.outHeight, 0L)
        }
        if (kind == "file") return Triple(0, 0, 0L)
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(file.path)
            val duration =
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                    ?.toLongOrNull() ?: 0L
            if (kind == "audio") return Triple(0, 0, maxOf(0L, duration))
            val width =
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                    ?.toIntOrNull() ?: 0
            val height =
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                    ?.toIntOrNull() ?: 0
            return Triple(maxOf(0, width), maxOf(0, height), maxOf(0L, duration))
        } catch (_: Exception) {
            // 部分来源的元数据不可读；原件已完整复制，仍允许用户保留并在外部打开。
            return Triple(0, 0, 0L)
        } finally {
            retriever.release()
        }
    }

    private fun queryName(uri: Uri): String? = query(uri, OpenableColumns.DISPLAY_NAME)

    private fun querySize(uri: Uri): Long? = query(uri, OpenableColumns.SIZE)?.toLongOrNull()

    private fun query(uri: Uri, column: String): String? {
        val cursor: Cursor = activity.contentResolver.query(uri, arrayOf(column), null, null, null) ?: return null
        cursor.use { return if (it.moveToFirst()) it.getString(0) else null }
    }

    private fun digest(file: File): String {
        val hash = MessageDigest.getInstance("SHA-256")
        FileInputStream(file).use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                hash.update(buffer, 0, count)
            }
        }
        return hash.digest().joinToString("") { "%02x".format(it) }
    }

    private fun extensionFor(mime: String, name: String?): String {
        val fromName = name?.substringAfterLast('.', "")?.lowercase()
        if (fromName != null && fromName.matches(Regex("[a-z0-9]{1,8}"))) {
            return ".$fromName"
        }
        val subtype = mime.substringAfter('/', "bin")
        when (subtype) {
            "jpeg" -> return ".jpg"
            "quicktime" -> return ".mov"
            "mpeg" -> return if (mime.startsWith("audio/")) ".mp3" else ".mpeg"
            "mp4" -> return if (mime.startsWith("audio/")) ".m4a" else ".mp4"
        }
        val safe = subtype.replace(Regex("[^a-zA-Z0-9]"), "").take(8)
        return if (safe.isEmpty()) ".bin" else ".$safe"
    }

    private fun matches(kind: String, mime: String): Boolean = when (kind) {
        "image" -> mime.startsWith("image/")
        "video" -> mime.startsWith("video/")
        "audio" -> mime.startsWith("audio/")
        "file" -> mime.startsWith("application/")
        else -> false
    }

    private class AttachmentFailure(val code: String, override val message: String) : Exception(message)

    companion object {
        // onActivityResult 的请求码全应用唯一（见 BackupBridge 注释）；本 bridge 使用 70x 段。
        private const val REQUEST_CODE = 704
        private const val CAMERA_REQUEST = 705
        private const val CAMERA_PERMISSION_REQUEST = 706
        private const val MAX_BYTES = 512L * 1024L * 1024L
        private const val CLONE_MAX_BYTES = 20L * 1024L * 1024L
        private const val SAFETY_BYTES = 4L * 1024L * 1024L
    }
}
