package app.yanzhen.tianlai

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.StatFs
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

class BackupBridge(private val activity: Activity) {
    private val executor = Executors.newSingleThreadExecutor()
    private val stagedImports = ConcurrentHashMap<String, File>()
    private var pending: MethodChannel.Result? = null
    private var pendingOperation: String? = null
    private var pendingSource: String? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickImport" -> pickImport(result)
            "releaseImport" -> {
                // Only consume a file we created for this bridge. Never delete
                // the caller's path or the original document from the picker.
                val staged = call.argument<String>("path")?.let { stagedImports.remove(it) }
                if (staged != null && !staged.delete() && staged.exists()) {
                    result.error("cleanup", "未能清除临时副本，请在系统设置中清理应用缓存。", null)
                } else {
                    result.success(null)
                }
            }
            "saveExport" -> saveFile(call.argument<String>("path"), call.argument<String>("name"), "application/zip", result)
            "saveFile" -> saveFile(call.argument<String>("path"), call.argument<String>("name"), call.argument<String>("mime") ?: "application/octet-stream", result)
            else -> result.notImplemented()
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        val operation = when (requestCode) {
            IMPORT_REQUEST -> "import"
            EXPORT_REQUEST -> "export"
            else -> return
        }
        if (pendingOperation != operation) return
        val callback = pending ?: return
        pending = null
        pendingOperation = null
        val source = pendingSource
        pendingSource = null
        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null) {
            callback.success(if (operation == "import") null else false)
            return
        }
        executor.execute {
            try {
                if (operation == "import") {
                    callbackOnMain(callback, copyImport(uri))
                } else {
                    if (source == null) throw BackupFailure("缺少导出文件")
                    copyExport(File(source), uri)
                    callbackOnMain(callback, true)
                }
            } catch (failure: BackupFailure) {
                errorOnMain(callback, "backup", failure.message)
            } catch (failure: Exception) {
                errorOnMain(callback, "backup", failure.message ?: "导出或导入失败")
            }
        }
    }

    private fun pickImport(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "文件选择尚未结束", null)
            return
        }
        pending = result
        pendingOperation = "import"
        try {
            activity.startActivityForResult(
                Intent(Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("application/zip"),
                IMPORT_REQUEST,
            )
        } catch (failure: Exception) {
            pending = null
            pendingOperation = null
            result.error("no_picker", failure.message ?: "没有可用的文件选择器", null)
        }
    }

    private fun saveFile(path: String?, name: String?, mime: String, result: MethodChannel.Result) {
        if (path == null || !File(path).exists()) {
            result.error("backup", "导出文件不存在", null)
            return
        }
        if (pending != null) {
            result.error("busy", "文件选择尚未结束", null)
            return
        }
        pending = result
        pendingOperation = "export"
        pendingSource = path
        try {
            activity.startActivityForResult(
                Intent(Intent.ACTION_CREATE_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(mime)
                    .putExtra(Intent.EXTRA_TITLE, name ?: "tianlai-file"),
                EXPORT_REQUEST,
            )
        } catch (failure: Exception) {
            pending = null
            pendingOperation = null
            pendingSource = null
            result.error("no_picker", failure.message ?: "没有可用的文件保存位置", null)
        }
    }

    private fun copyImport(uri: Uri): String {
        val directory = File(activity.cacheDir, "backup-imports")
        if (!directory.mkdirs() && !directory.isDirectory) {
            throw BackupFailure("无法创建导入目录")
        }
        val target = File(directory, "${UUID.randomUUID()}.zip")
        val available = StatFs(directory.path).availableBytes
        try {
            activity.contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(target).use { output ->
                    var total = 0L
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        total += count
                        if (total > MAX_BYTES || total > available) {
                            throw BackupFailure("导入包超出存储空间或大小限制")
                        }
                        output.write(buffer, 0, count)
                    }
                    output.fd.sync()
                }
            } ?: throw BackupFailure("无法读取导入包")
            stagedImports[target.absolutePath] = target
            return target.absolutePath
        } catch (failure: Exception) {
            target.delete()
            if (failure is BackupFailure) throw failure
            throw BackupFailure(failure.message ?: "导入包复制失败")
        }
    }

    private fun copyExport(source: File, uri: Uri) {
        if (!source.exists()) throw BackupFailure("导出文件不存在")
        activity.contentResolver.openOutputStream(uri)?.use { output ->
            FileInputStream(source).use { input ->
                input.copyTo(output)
            }
            output.flush()
        } ?: throw BackupFailure("无法写入导出位置")
    }

    private fun callbackOnMain(result: MethodChannel.Result, value: Any?) {
        activity.runOnUiThread { result.success(value) }
    }

    private fun errorOnMain(result: MethodChannel.Result, code: String, message: String?) {
        activity.runOnUiThread { result.error(code, message, null) }
    }

    private class BackupFailure(message: String) : Exception(message)

    companion object {
        // onActivityResult 的请求码必须全应用唯一：MainActivity 把结果按码
        // 分发给各 bridge，撞号会让先分发的 bridge 吃掉别人的结果，Dart 侧
        // 的 await 永不返回（历史 bug：705/706 与相机、Health Connect 冲突，
        // 金句卡保存和导出 ZIP 的转圈永不停）。本 bridge 使用 73x 段。
        private const val IMPORT_REQUEST = 730
        private const val EXPORT_REQUEST = 731
        private const val MAX_BYTES = 1024L * 1024L * 1024L
    }
}
