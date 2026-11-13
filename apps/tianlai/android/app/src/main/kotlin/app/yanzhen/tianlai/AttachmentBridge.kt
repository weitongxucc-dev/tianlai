package app.yanzhen.tianlai

import android.app.Activity
import android.content.Intent
import android.database.Cursor
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.StatFs
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.Executors

class AttachmentBridge(private val activity: Activity) {
    private val executor = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null
    private var pendingKind: String? = null

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQUEST_CODE) return
        val callback = pending ?: return
        pending = null
        val kind = pendingKind
        pendingKind = null
        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null || kind == null) {
            callback.success(null)
            return
        }
        executor.execute {
            try {
                val value = copy(uri, kind)
                activity.runOnUiThread { callback.success(value) }
            } catch (failure: AttachmentFailure) {
                activity.runOnUiThread { callback.error(failure.code, failure.message, null) }
            } catch (failure: Exception) {
                activity.runOnUiThread {
                    callback.error("copy_failed", failure.message ?: "附件复制失败", null)
                }
            }
        }
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pick" -> pick(call.argument<String>("kind"), result)
            "open" -> open(call, result)
            else -> result.notImplemented()
        }
    }

    private fun pick(kind: String?, result: MethodChannel.Result) {
        if (kind !in listOf("image", "video")) {
            result.error("unsupported", "附件类型不支持", null)
            return
        }
        if (pending != null) {
            result.error("busy", "附件选择尚未结束", null)
            return
        }
        pending = result
        pendingKind = kind
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(if (kind == "image") "image/*" else "video/*")
        activity.startActivityForResult(intent, REQUEST_CODE)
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

    private fun copy(uri: Uri, kind: String): Map<String, Any> {
        val resolver = activity.contentResolver
        val mime = resolver.getType(uri)?.lowercase()
            ?: throw AttachmentFailure("unsupported", "无法识别附件类型")
        if ((kind == "image" && !mime.startsWith("image/")) ||
            (kind == "video" && !mime.startsWith("video/"))) {
            throw AttachmentFailure("unsupported", "所选附件类型与入口不匹配")
        }
        val size = querySize(uri)
        val available = StatFs(activity.filesDir.path).availableBytes
        if (size != null && (size > MAX_BYTES || size > available - SAFETY_BYTES)) {
            throw AttachmentFailure("storage", "存储空间不足，草稿已保留")
        }
        val name = queryName(uri) ?: "附件"
        val extension = extensionFor(mime)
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
            val metadata = metadata(target, mime, kind)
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

    private fun metadata(file: File, mime: String, kind: String): Triple<Int, Int, Long> {
        if (kind == "image") {
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.path, options)
            if (options.outWidth <= 0 || options.outHeight <= 0) {
                throw AttachmentFailure("unsupported", "图片原件无法读取，草稿已保留")
            }
            return Triple(options.outWidth, options.outHeight, 0L)
        }
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(file.path)
            val width = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            val height = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            val duration = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            if (width <= 0 || height <= 0 || duration <= 0) {
                throw AttachmentFailure("unsupported", "视频原件元数据不完整，草稿已保留")
            }
            return Triple(width, height, duration)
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

    private fun extensionFor(mime: String): String = when (mime.substringAfter('/', "bin")) {
        "jpeg" -> ".jpg"
        "quicktime" -> ".mov"
        else -> ".${mime.substringAfter('/', "bin").replace(Regex("[^a-zA-Z0-9]"), "")}".take(10)
    }

    private class AttachmentFailure(val code: String, override val message: String) : Exception(message)

    companion object {
        private const val REQUEST_CODE = 704
        private const val MAX_BYTES = 512L * 1024L * 1024L
        private const val SAFETY_BYTES = 4L * 1024L * 1024L
    }
}
