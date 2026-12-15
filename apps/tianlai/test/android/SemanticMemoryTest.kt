package app.yanzhen.tianlai

import java.io.File
import java.nio.channels.FileChannel
import kotlin.math.abs
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SemanticMemoryTest {
    private val assets = File(
        System.getProperty("tianlai.semantic.assets", "android/app/src/uitest/assets/semantic")
    )
    private val tokenizer = assets.resolve("vocab.txt").bufferedReader().use { BertWordPiece(it) }

    @Test fun casedChineseAndWordPiece() {
        assertArrayEquals(longArrayOf(101, 2769, 1599, 3614, 8024, 8701, 106, 100, 102),
            tokenizer.encode("我喜欢，hello! Hello"))
        assertArrayEquals(longArrayOf(101, 8425, 102), tokenizer.encode("ab\u0000c"))
        assertArrayEquals(longArrayOf(101, 100, 102), tokenizer.encode("x".repeat(101)))
        assertArrayEquals(longArrayOf(101, 102), tokenizer.encode(""))
        val long = tokenizer.encode("我".repeat(200))
        assertEquals(128, long.size)
        assertEquals(102L, long.last())
        val small = BertWordPiece("[PAD]\n[UNK]\n[CLS]\n[SEP]\napp\n##le\n".reader())
        assertArrayEquals(longArrayOf(2, 4, 5, 1, 3), small.encode("apple applezzz"))
    }

    @Test fun localInferenceAndBatchPadding() {
        val model = assets.resolve("bge.onnx").inputStream().channel.use {
            it.map(FileChannel.MapMode.READ_ONLY, 0, it.size())
        }
        SemanticEncoder(tokenizer, model).use { encoder ->
            val query = "我喜欢在海边散步"
            val single = encoder.encode(listOf(query)).single()
            val phrases = listOf(query, "我爱沿着海岸走走", "电脑的充电器坏了", "花园".repeat(90))
            val batch = encoder.encode(List(16) { phrases[it % phrases.size] })
            assertEquals(16, batch.size)
            fun dot(a: FloatArray, b: FloatArray) = a.indices.sumOf { a[it].toDouble() * b[it] }
            for (vector in batch) {
                assertEquals(512, vector.size)
                assertTrue(abs(dot(vector, vector) - 1.0) < 0.00001)
            }
            val self = dot(single, batch[0])
            val related = dot(batch[0], batch[1])
            val other = dot(batch[0], batch[2])
            println("batch=16 width=512 self=$self related=$related other=$other")
            assertTrue(self > 0.99)
            assertTrue(related > other)
        }
    }

    @Test fun distributionNoticesArePresent() {
        for (name in listOf("LICENSE-BGE.txt", "ORT-LICENSE.txt", "ORT-ThirdPartyNotices.txt")) {
            assertTrue(name, assets.resolve(name).length() > 0)
        }
    }
}
