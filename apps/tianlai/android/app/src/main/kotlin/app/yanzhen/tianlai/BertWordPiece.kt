package app.yanzhen.tianlai

import java.io.Reader

/** Cased BERT basic tokenization and greedy WordPiece, with vocabulary line IDs. */
internal class BertWordPiece(reader: Reader) {
    private val ids = reader.readLines().withIndex().associate { it.value to it.index.toLong() }
    private val cls = ids.getValue("[CLS]")
    private val sep = ids.getValue("[SEP]")
    private val unknown = ids.getValue("[UNK]")
    private val special = listOf("[CLS]", "[SEP]", "[UNK]", "[PAD]", "[MASK]")

    init { require(ids["[PAD]"] == 0L) }

    fun encode(text: String): LongArray {
        val tokens = ArrayList<Long>(128)
        tokens.add(cls)
        val word = StringBuilder()
        fun flush() {
            if (word.isEmpty()) return
            val raw = word.toString()
            word.setLength(0)
            val before = tokens.size
            var start = 0
            while (start < raw.length) {
                var end = raw.length
                var piece: Long? = null
                if (raw.codePointCount(0, raw.length) <= 100) {
                    while (end > start) {
                        val key = (if (start == 0) "" else "##") + raw.substring(start, end)
                        piece = ids[key]
                        if (piece != null) break
                        end = raw.offsetByCodePoints(end, -1)
                    }
                }
                if (piece == null) {
                    tokens.subList(before, tokens.size).clear()
                    tokens.add(unknown)
                    break
                }
                tokens.add(piece)
                start = end
            }
        }

        var index = 0
        while (index < text.length && tokens.size < 127) {
            val cp = text.codePointAt(index)
            val specialToken = if (cp == 91) special.firstOrNull { text.startsWith(it, index) } else null
            if (specialToken != null) {
                flush()
                tokens.add(ids.getValue(specialToken))
                index += specialToken.length
                continue
            }
            index += Character.charCount(cp)
            val type = Character.getType(cp)
            when {
                cp == 9 || cp == 10 || cp == 13 || type == Character.SPACE_SEPARATOR.toInt() -> flush()
                cp == 0xfffd || type == Character.CONTROL.toInt() || type == Character.FORMAT.toInt() -> continue
                isChinese(cp) || isPunctuation(cp, type) -> {
                    flush()
                    tokens.add(ids[String(Character.toChars(cp))] ?: unknown)
                }
                else -> word.appendCodePoint(cp)
            }
        }
        flush()
        val result = LongArray(minOf(tokens.size, 127) + 1)
        for (i in 0 until result.lastIndex) result[i] = tokens[i]
        result[result.lastIndex] = sep
        return result
    }

    private fun isChinese(c: Int) = c in 0x4E00..0x9FFF || c in 0x3400..0x4DBF ||
        c in 0x20000..0x2A6DF || c in 0x2A700..0x2B73F || c in 0x2B740..0x2B81F ||
        c in 0x2B820..0x2CEAF || c in 0xF900..0xFAFF || c in 0x2F800..0x2FA1F

    private fun isPunctuation(c: Int, type: Int) = c in 33..47 || c in 58..64 ||
        c in 91..96 || c in 123..126 ||
        type in Character.DASH_PUNCTUATION.toInt()..Character.OTHER_PUNCTUATION.toInt() ||
        type == Character.INITIAL_QUOTE_PUNCTUATION.toInt() ||
        type == Character.FINAL_QUOTE_PUNCTUATION.toInt()
}
