package com.dingo.darkroom

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import io.flutter.plugin.common.BasicMessageChannel
import io.flutter.plugin.common.BinaryCodec
import io.flutter.plugin.common.BinaryMessenger
import java.nio.ByteBuffer
import java.nio.ByteOrder

// darkroom/decode: a capture's JPEG decoded by Android's own decoder
// (lib/core/processing/capture_decode.dart; Debug > Film Engine 2). Asked
// from a Dart isolate and answered on a background thread, so neither the
// screen's thread nor Dart's waits on it.
//
// The request: the sample (4 bytes, little-endian: 1, 2, 4 or 8, a
// fraction of the size each way), then the file's path (UTF-8). The
// answer: width, height and a third number (4 bytes each, little-endian),
// then the pixels (RGBA, as stored: not turned by EXIF, colours as the
// file has them). A failure is width 0, the third number the length of the
// reason that follows; Dart then decodes the capture itself.
object CaptureDecode {
    fun register(messenger: BinaryMessenger) {
        val queue = messenger.makeBackgroundTaskQueue()
        BasicMessageChannel(messenger, "darkroom/decode", BinaryCodec.INSTANCE, queue)
            .setMessageHandler { message, reply ->
                val answer = try {
                    if (message == null) failure("no request") else decode(message)
                } catch (t: Throwable) {
                    // (out of memory too: the picture is big)
                    try {
                        failure(t.toString())
                    } catch (e: Throwable) {
                        null
                    }
                }
                reply.reply(answer)
            }
    }

    // (direct, and left at its end: the engine sends what lies before a
    // reply's position)
    private fun failure(why: String): ByteBuffer {
        val text = why.toByteArray(Charsets.UTF_8)
        val out = ByteBuffer.allocateDirect(12 + text.size).order(ByteOrder.LITTLE_ENDIAN)
        out.putInt(0).putInt(0).putInt(text.size)
        out.put(text)
        return out
    }

    private fun decode(message: ByteBuffer): ByteBuffer {
        message.order(ByteOrder.LITTLE_ENDIAN)
        val sample = message.getInt()
        val name = ByteArray(message.remaining())
        message.get(name)
        val path = String(name, Charsets.UTF_8)
        if (sample != 1 && sample != 2 && sample != 4 && sample != 8) return failure("sample $sample")
        val options = BitmapFactory.Options()
        options.inSampleSize = sample
        options.inPreferredConfig = Bitmap.Config.ARGB_8888
        options.inScaled = false
        var bitmap: Bitmap = BitmapFactory.decodeFile(path, options) ?: return failure("could not decode")
        try {
            if (bitmap.config != Bitmap.Config.ARGB_8888) {
                val plain: Bitmap = bitmap.copy(Bitmap.Config.ARGB_8888, false)
                    ?: return failure("not 8-bit colour")
                bitmap.recycle()
                bitmap = plain
            }
            val w = bitmap.width
            val h = bitmap.height
            if (bitmap.rowBytes != w * 4) return failure("rows of ${bitmap.rowBytes} bytes for $w pixels")
            val out = ByteBuffer.allocateDirect(12 + w * h * 4).order(ByteOrder.LITTLE_ENDIAN)
            out.putInt(w).putInt(h).putInt(0)
            // (8888 is stored red, green, blue, alpha)
            bitmap.copyPixelsToBuffer(out)
            return out
        } finally {
            bitmap.recycle()
        }
    }
}
