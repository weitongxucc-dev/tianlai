package app.yanzhen.tianlai

import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.pdf.PdfDocument
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import java.io.File
import kotlin.math.min

/** One photo per plate, followed by as many caption pages as needed. */
internal object GrowthBookPdf {
    fun write(output: File, title: String, pages: List<Map<String, String>>) {
        require(pages.isNotEmpty()) { "成长册没有照片" }
        output.parentFile?.mkdirs()
        val ink = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.BLACK; textSize = 14f }
        val imagePaint = Paint(Paint.FILTER_BITMAP_FLAG)
        var pageNumber = 0
        val document = PdfDocument()
        try {
            for ((index, item) in pages.withIndex()) {
                val path = requireNotNull(item["path"])
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(path, bounds)
                require(bounds.outWidth > 0 && bounds.outHeight > 0) { "照片原件读取失败" }
                var sample = 1
                while (maxOf(bounds.outWidth, bounds.outHeight) / sample > 2400) sample *= 2
                val photo = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample }) ?: error("照片原件读取失败")
                val text = listOfNotNull(if (index == 0) title else null, item["chapter"], item["date"], item["caption"]).filter { it.isNotBlank() }.joinToString("\n")
                val layout = StaticLayout.Builder.obtain(text, 0, text.length, ink, 515).setAlignment(Layout.Alignment.ALIGN_NORMAL).build()
                var line = 0
                var first = true
                try {
                    do {
                        val page = document.startPage(PdfDocument.PageInfo.Builder(595, 842, ++pageNumber).create())
                        try {
                            val canvas = page.canvas
                            val top = if (first) 596 else 42
                            if (first) {
                                val scale = min(515f / photo.width, 536f / photo.height)
                                val w = photo.width * scale
                                val h = photo.height * scale
                                val x = (595f - w) / 2
                                val y = 42f + (536f - h) / 2
                                canvas.drawBitmap(photo, null, RectF(x, y, x + w, y + h), imagePaint)
                            }
                            val start = layout.getLineTop(line)
                            var end = line + 1
                            while (end < layout.lineCount && layout.getLineBottom(end) - start <= 802 - top) end++
                            canvas.save()
                            canvas.clipRect(40, top, 555, top + layout.getLineTop(end) - start)
                            canvas.translate(40f, (top - start).toFloat())
                            layout.draw(canvas)
                            canvas.restore()
                            line = end
                            first = false
                        } finally { document.finishPage(page) }
                    } while (line < layout.lineCount)
                } finally { photo.recycle() }
            }
            output.outputStream().use { document.writeTo(it); it.fd.sync() }
        } finally { document.close() }
    }
}
