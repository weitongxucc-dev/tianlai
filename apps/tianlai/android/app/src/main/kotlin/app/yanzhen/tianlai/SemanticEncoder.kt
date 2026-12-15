package app.yanzhen.tianlai

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtLoggingLevel
import ai.onnxruntime.OrtSession
import java.nio.ByteBuffer
import java.nio.LongBuffer
import kotlin.math.sqrt

/** The exported graph selects the CLS embedding. Only numeric tensors reach ONNX. */
internal class SemanticEncoder(
    private val tokenizer: BertWordPiece,
    model: ByteBuffer
) : AutoCloseable {
    private val environment = OrtEnvironment.getEnvironment()
    private val session = OrtSession.SessionOptions().use { options ->
        options.setIntraOpNumThreads(2)
        options.setInterOpNumThreads(1)
        options.setSessionLogLevel(OrtLoggingLevel.ORT_LOGGING_LEVEL_ERROR)
        environment.createSession(model, options)
    }

    fun encode(texts: List<String>): List<FloatArray> {
        if (texts.isEmpty()) return emptyList()
        val rows = texts.map(tokenizer::encode)
        val width = rows.maxOf { it.size }
        val shape = longArrayOf(rows.size.toLong(), width.toLong())
        val ids = LongArray(width * rows.size)
        val masks = LongArray(ids.size)
        rows.forEachIndexed { i, row ->
            val offset = i * width
            row.copyInto(ids, offset)
            masks.fill(1L, offset, offset + row.size)
        }
        fun tensor(values: LongArray) =
            OnnxTensor.createTensor(environment, LongBuffer.wrap(values), shape)

        tensor(ids).use { input ->
            tensor(masks).use { mask ->
                tensor(LongArray(ids.size)).use { types ->
                    val inputs = mapOf("input_ids" to input, "attention_mask" to mask, "token_type_ids" to types)
                    session.run(inputs).use { result ->
                        val output = result[0] as OnnxTensor
                        check(output.info.shape.contentEquals(longArrayOf(rows.size.toLong(), 512)))
                        val buffer = output.floatBuffer
                        return List(rows.size) {
                            val vector = FloatArray(512)
                            buffer.get(vector)
                            val norm = sqrt(vector.sumOf { it.toDouble() * it }).toFloat()
                            check(norm.isFinite() && norm > 0f)
                            for (i in vector.indices) vector[i] /= norm
                            vector
                        }
                    }
                }
            }
        }
    }

    override fun close() = session.close()
}
