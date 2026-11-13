package app.yanzhen.tianlai

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class AlbumShareBridge {
    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "render") {
            result.notImplemented()
            return
        }
        try {
            val source = File(call.argument<String>("sourcePath") ?: error("缺少照片原件"))
            val output = File(call.argument<String>("outputPath") ?: error("缺少输出路径"))
            val quote = call.argument<String>("quote") ?: error("缺少金句")
            val signature = call.argument<String>("signature")
            val date = call.argument<String>("date")
            val template = call.argument<String>("template") ?: "clear"
            val ratio = call.argument<String>("ratio") ?: "portrait"
            val sourceBitmap = BitmapFactory.decodeFile(source.path)
                ?: error("照片原件无法解码")
            output.parentFile?.mkdirs()
            try {
                render(sourceBitmap, output, quote, signature, date, template, ratio)
            } finally {
                sourceBitmap.recycle()
            }
            result.success(true)
        } catch (failure: Exception) {
            result.error("album_share", failure.message ?: "金句图生成失败", null)
        }
    }

    private fun render(
        source: Bitmap,
        output: File,
        quote: String,
        signature: String?,
        date: String?,
        template: String,
        ratio: String,
    ) {
        val (width, height) = when (ratio) {
            "square" -> 2048 to 2048
            "story" -> 1152 to 2048
            "portrait" -> 1536 to 2048
            else -> error("不支持的金句卡比例")
        }
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val background = when (template) {
            "dark" -> Color.rgb(20, 22, 27)
            "filmPaper" -> Color.rgb(237, 226, 204)
            else -> Color.WHITE
        }
        canvas.drawColor(background)
        val imageRect = when (template) {
            "filmPaper" -> RectF(90f, 90f, 1446f, 1120f)
            else -> RectF(0f, 0f, width.toFloat(), 1160f)
        }
        drawCrop(canvas, source, imageRect)
        if (template == "filmPaper") {
            val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 8f
                color = Color.rgb(45, 40, 34)
            }
            canvas.drawRect(imageRect, border)
        }
        if (template == "dark") {
            canvas.drawRect(0f, 0f, width.toFloat(), 1160f, Paint().apply { color = 0x44000000 })
        }
        val textColor = if (template == "dark") Color.WHITE else Color.rgb(35, 35, 35)
        val quotePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = textColor
            textSize = 72f
            typeface = Typeface.create("sans-serif", Typeface.BOLD)
        }
        val bodyTop = if (template == "filmPaper") 1240f else 1300f
        drawWrapped(
            canvas,
            quote,
            quotePaint,
            110f,
            bodyTop,
            width - 220f,
            100f,
            height - 300f,
        )
        val secondary = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = if (template == "dark") 0xffd9dce5.toInt() else 0xff5d5a55.toInt()
            textSize = 34f
            typeface = Typeface.create("sans-serif", Typeface.NORMAL)
        }
        var y = height - 180f
        if (!signature.isNullOrBlank()) {
            canvas.drawText(signature, 110f, y, secondary)
            y += 54f
        }
        if (!date.isNullOrBlank()) canvas.drawText(date, 110f, y, secondary)
        FileOutputStream(output).use { stream ->
            check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)) { "PNG 写入失败" }
            stream.fd.sync()
        }
        bitmap.recycle()
    }

    private fun drawCrop(canvas: Canvas, source: Bitmap, target: RectF) {
        val sourceRatio = source.width.toFloat() / source.height.toFloat()
        val targetRatio = target.width() / target.height()
        val crop = if (sourceRatio > targetRatio) {
            val width = (source.height * targetRatio).toInt()
            Rect((source.width - width) / 2, 0, (source.width + width) / 2, source.height)
        } else {
            val height = (source.width / targetRatio).toInt()
            Rect(0, (source.height - height) / 2, source.width, (source.height + height) / 2)
        }
        canvas.drawBitmap(source, crop, target, Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG))
    }

    private fun drawWrapped(
        canvas: Canvas,
        text: String,
        paint: Paint,
        x: Float,
        top: Float,
        maxWidth: Float,
        lineHeight: Float,
        bottom: Float,
    ) {
        check(top + paint.fontMetrics.ascent >= 0f) { "金句起始位置无效" }
        var y = top
        var line = ""
        for (char in text) {
            val candidate = line + char
            if (paint.measureText(candidate) > maxWidth && line.isNotEmpty()) {
                check(y + paint.fontMetrics.descent <= bottom) { "金句过长，无法放入该比例" }
                canvas.drawText(line, x, y, paint)
                y += lineHeight
                line = char.toString()
            } else {
                line = candidate
            }
        }
        if (line.isNotEmpty()) {
            check(y + paint.fontMetrics.descent <= bottom) { "金句过长，无法放入该比例" }
            canvas.drawText(line, x, y, paint)
        }
    }
}
