package app.yanzhen.tianlai

import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

internal class WavSegment(directory: File, ordinal: Int) : AutoCloseable {
    private val file = RandomAccessFile(File(directory, "segment-%06d.wav".format(ordinal)), "rw")
    var payloadBytes = 0L
        private set

    init {
        check(file.length() == 0L) { "原音片段已存在，不能覆盖" }
        file.write(ByteArray(44))
        checkpoint()
    }

    fun write(buffer: ByteArray, count: Int) {
        file.seek(44 + payloadBytes)
        file.write(buffer, 0, count)
        payloadBytes += count
    }

    fun checkpoint() {
        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
            .put("RIFF".toByteArray()).putInt((payloadBytes + 36).toInt())
            .put("WAVEfmt ".toByteArray()).putInt(16).putShort(1).putShort(1)
            .putInt(16000).putInt(32000).putShort(2).putShort(16)
            .put("data".toByteArray()).putInt(payloadBytes.toInt()).array()
        file.seek(0)
        file.write(header)
        file.fd.sync()
    }

    override fun close() {
        try { checkpoint() } finally { file.close() }
    }
}
