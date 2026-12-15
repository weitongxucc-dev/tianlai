package app.yanzhen.tianlai

import android.content.res.AssetManager
import io.flutter.plugin.common.MethodChannel
import java.io.FileInputStream
import java.nio.channels.FileChannel
import java.util.concurrent.Executors

/** Channel registration and removal are on the platform thread. All native
 * session access, including disposal, runs on one serial worker. */
internal class SemanticMemoryBridge(
    private val assets: AssetManager,
    private val channel: MethodChannel
) : AutoCloseable {
    private val worker = Executors.newSingleThreadExecutor()
    private var encoder: SemanticEncoder? = null
    @Volatile private var closed = false

    init {
        channel.setMethodCallHandler { call, result ->
            val args = call.arguments as? List<*>
            when {
                call.method != "encode" -> result.notImplemented()
                args == null || args.size > 16 || args.any { it !is String } ->
                    result.error("invalid_input", "请选取不超过 16 段文字。", null)
                closed -> unavailable(result)
                else -> worker.execute {
                    if (closed) return@execute unavailable(result)
                    val vectors = try {
                        val current = encoder ?: load().also { encoder = it }
                        current.encode(args.map { it as String })
                    } catch (_: Exception) {
                        null
                    } catch (_: LinkageError) {
                        null
                    }
                    if (closed || vectors == null) unavailable(result) else result.success(vectors)
                }
            }
        }
    }

    private fun unavailable(result: MethodChannel.Result) =
        result.error("unavailable", "本机暂时无法使用语义查找。", null)

    private fun load(): SemanticEncoder {
        val tokenizer = assets.open("semantic/vocab.txt").bufferedReader().use { BertWordPiece(it) }
        val model = assets.openFd("semantic/bge.onnx").use { fd ->
            FileInputStream(fd.fileDescriptor).channel.use { file ->
                file.map(FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.length)
            }
        }
        return SemanticEncoder(tokenizer, model)
    }

    override fun close() {
        if (closed) return
        closed = true
        channel.setMethodCallHandler(null)
        worker.execute { encoder?.close(); encoder = null }
        worker.shutdown()
    }
}
