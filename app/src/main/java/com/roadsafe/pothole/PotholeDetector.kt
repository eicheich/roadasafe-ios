package com.roadsafe.pothole

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.util.Log
import androidx.camera.core.ImageProxy
import org.tensorflow.lite.Interpreter
import org.tensorflow.lite.gpu.CompatibilityList
import org.tensorflow.lite.gpu.GpuDelegate
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.nio.MappedByteBuffer
import java.nio.channels.FileChannel
import kotlin.math.max
import kotlin.math.min

data class Detection(
    val x1: Float,
    val y1: Float,
    val x2: Float,
    val y2: Float,
    val score: Float
)

class PotholeDetector(context: Context) {

    private val interpreter: Interpreter
    private var gpuDelegate: GpuDelegate? = null
    val backend: String

    private val inputSize: Int
    private val numAnchors: Int
    private val detOutIndex: Int
    private val protoOutIndex: Int

    private val inputBuffer: ByteBuffer
    private val floatInputBuffer: FloatBuffer
    private val inputFloats: FloatArray
    private val pixels: IntArray
    private val letterboxBitmap: Bitmap
    private val canvas: Canvas
    private val matrix = Matrix()
    private val bitmapPaint = Paint(Paint.FILTER_BITMAP_FLAG)

    private val output0Buffer: ByteBuffer
    private val output1Buffer: ByteBuffer
    private val output0Flat: FloatArray

    private var srcBitmap: Bitmap? = null
    private var packedRgbaBuffer: ByteBuffer? = null

    init {
        val model = loadModelFile(context, MODEL_ASSET)
        var createdDelegate: GpuDelegate? = null
        var createdInterpreter: Interpreter? = null
        var chosenBackend = "CPU"

        try {
            val compatList = CompatibilityList()
            if (compatList.isDelegateSupportedOnThisDevice) {
                createdDelegate = GpuDelegate(compatList.bestOptionsForThisDevice)
                val opts = Interpreter.Options().apply {
                    addDelegate(createdDelegate)
                    setNumThreads(4)
                }
                createdInterpreter = Interpreter(model, opts)
                chosenBackend = "GPU"
            }
        } catch (t: Throwable) {
            Log.w(TAG, "GPU init failed, using CPU", t)
            createdInterpreter?.close()
            createdDelegate?.close()
            createdInterpreter = null
            createdDelegate = null
        }

        if (createdInterpreter == null) {
            val cpuOpts = Interpreter.Options().apply {
                setNumThreads(4)
                setUseXNNPACK(true)
            }
            createdInterpreter = Interpreter(model, cpuOpts)
            chosenBackend = "CPU"
        }

        gpuDelegate = createdDelegate
        interpreter = createdInterpreter
        backend = chosenBackend

        inputSize = interpreter.getInputTensor(0).shape()[1]
        val shape0 = interpreter.getOutputTensor(0).shape()
        if (shape0.size >= 3 && shape0[1] == NUM_CHANNELS) {
            detOutIndex = 0
            protoOutIndex = 1
            numAnchors = shape0[2]
        } else {
            detOutIndex = 1
            protoOutIndex = 0
            numAnchors = interpreter.getOutputTensor(1).shape()[2]
        }

        inputBuffer = ByteBuffer.allocateDirect(4 * inputSize * inputSize * 3)
            .order(ByteOrder.nativeOrder())
        floatInputBuffer = inputBuffer.asFloatBuffer()
        inputFloats = FloatArray(inputSize * inputSize * 3)
        pixels = IntArray(inputSize * inputSize)
        letterboxBitmap = Bitmap.createBitmap(inputSize, inputSize, Bitmap.Config.ARGB_8888)
        canvas = Canvas(letterboxBitmap)

        output0Flat = FloatArray(NUM_CHANNELS * numAnchors)
        output0Buffer = ByteBuffer.allocateDirect(4 * NUM_CHANNELS * numAnchors)
            .order(ByteOrder.nativeOrder())
        val protoElems = interpreter.getOutputTensor(protoOutIndex).numElements()
        output1Buffer = ByteBuffer.allocateDirect(4 * protoElems)
            .order(ByteOrder.nativeOrder())
    }

    /** Runs detection on an RGBA_8888 ImageProxy and returns normalized [0..1] boxes in rotated frame coords. */
    fun detect(imageProxy: ImageProxy): Triple<List<Detection>, Int, Int> {
        val srcW = imageProxy.width
        val srcH = imageProxy.height
        val rotation = imageProxy.imageInfo.rotationDegrees

        val bmp = copyRgbaToBitmap(imageProxy, srcW, srcH)

        val rotW = if (rotation % 180 == 90) srcH else srcW
        val rotH = if (rotation % 180 == 90) srcW else srcH
        val scale = min(inputSize.toFloat() / rotW, inputSize.toFloat() / rotH)
        val padX = (inputSize - rotW * scale) / 2f
        val padY = (inputSize - rotH * scale) / 2f

        matrix.reset()
        matrix.postTranslate(-srcW / 2f, -srcH / 2f)
        matrix.postRotate(rotation.toFloat())
        matrix.postScale(scale, scale)
        matrix.postTranslate(inputSize / 2f, inputSize / 2f)

        canvas.drawColor(LETTERBOX_GRAY)
        canvas.drawBitmap(bmp, matrix, bitmapPaint)

        letterboxBitmap.getPixels(pixels, 0, inputSize, 0, 0, inputSize, inputSize)
        var idx = 0
        for (px in pixels) {
            inputFloats[idx++] = ((px shr 16) and 0xFF) * INV_255
            inputFloats[idx++] = ((px shr 8) and 0xFF) * INV_255
            inputFloats[idx++] = (px and 0xFF) * INV_255
        }
        floatInputBuffer.rewind()
        floatInputBuffer.put(inputFloats)
        inputBuffer.rewind()
        output0Buffer.rewind()
        output1Buffer.rewind()

        val outputs = hashMapOf<Int, Any>(
            detOutIndex to output0Buffer,
            protoOutIndex to output1Buffer
        )
        interpreter.runForMultipleInputsOutputs(arrayOf(inputBuffer), outputs)

        output0Buffer.rewind()
        output0Buffer.asFloatBuffer().get(output0Flat)

        val detections = decodeAndNms(
            output = output0Flat,
            numAnchors = numAnchors,
            padX = padX,
            padY = padY,
            scaledW = rotW * scale,
            scaledH = rotH * scale
        )
        return Triple(detections, rotW, rotH)
    }

    private fun copyRgbaToBitmap(imageProxy: ImageProxy, width: Int, height: Int): Bitmap {
        var bmp = srcBitmap
        if (bmp == null || bmp.width != width || bmp.height != height) {
            bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            srcBitmap = bmp
        }
        val plane = imageProxy.planes[0]
        val buf = plane.buffer
        buf.rewind()
        val rowBytes = width * 4
        val rowStride = plane.rowStride

        if (rowStride == rowBytes) {
            bmp.copyPixelsFromBuffer(buf)
        } else {
            var packed = packedRgbaBuffer
            if (packed == null || packed.capacity() < rowBytes * height) {
                packed = ByteBuffer.allocateDirect(rowBytes * height)
                packedRgbaBuffer = packed
            }
            packed.clear()
            val rowTmp = ByteArray(rowBytes)
            for (r in 0 until height) {
                buf.position(r * rowStride)
                buf.get(rowTmp, 0, rowBytes)
                packed.put(rowTmp)
            }
            packed.rewind()
            bmp.copyPixelsFromBuffer(packed)
        }
        return bmp
    }

    fun close() {
        interpreter.close()
        gpuDelegate?.close()
    }

    private fun loadModelFile(context: Context, assetName: String): MappedByteBuffer {
        val afd = context.assets.openFd(assetName)
        FileInputStream(afd.fileDescriptor).use { fis ->
            return fis.channel.map(FileChannel.MapMode.READ_ONLY, afd.startOffset, afd.length)
        }
    }

    companion object {
        private const val TAG = "PotholeDetector"
        const val MODEL_ASSET = "best_model.tflite"
        const val NUM_CHANNELS = 37
        const val DEFAULT_NUM_ANCHORS = 2100
        const val CONF_THRESHOLD = 0.45f
        const val IOU_THRESHOLD = 0.45f
        private const val INV_255 = 1f / 255f
        private const val LETTERBOX_GRAY = 0xFF727272.toInt()

        /**
         * Decodes [1, 37, numAnchors] YOLO11s-seg detection head (ignoring 32 mask coeffs)
         * and applies greedy NMS, returning normalized [0..1] boxes in rotated-frame space.
         */
        fun decodeAndNms(
            output: FloatArray,
            numAnchors: Int = DEFAULT_NUM_ANCHORS,
            padX: Float,
            padY: Float,
            scaledW: Float,
            scaledH: Float,
            confThreshold: Float = CONF_THRESHOLD,
            iouThreshold: Float = IOU_THRESHOLD
        ): List<Detection> {
            val candidates = ArrayList<Detection>(16)
            val cxOffset = 0
            val cyOffset = numAnchors
            val wOffset = 2 * numAnchors
            val hOffset = 3 * numAnchors
            val scoreOffset = 4 * numAnchors

            for (i in 0 until numAnchors) {
                val score = output[scoreOffset + i]
                if (score < confThreshold) continue

                val cx = output[cxOffset + i]
                val cy = output[cyOffset + i]
                val w = output[wOffset + i]
                val h = output[hOffset + i]

                val x1 = ((cx - w * 0.5f - padX) / scaledW).coerceIn(0f, 1f)
                val y1 = ((cy - h * 0.5f - padY) / scaledH).coerceIn(0f, 1f)
                val x2 = ((cx + w * 0.5f - padX) / scaledW).coerceIn(0f, 1f)
                val y2 = ((cy + h * 0.5f - padY) / scaledH).coerceIn(0f, 1f)

                if (x2 > x1 && y2 > y1) {
                    candidates.add(Detection(x1, y1, x2, y2, score))
                }
            }

            if (candidates.size <= 1) return candidates

            candidates.sortByDescending { it.score }
            val kept = ArrayList<Detection>(candidates.size)
            val suppressed = BooleanArray(candidates.size)

            for (i in candidates.indices) {
                if (suppressed[i]) continue
                val a = candidates[i]
                kept.add(a)
                for (j in i + 1 until candidates.size) {
                    if (!suppressed[j] && iou(a, candidates[j]) > iouThreshold) {
                        suppressed[j] = true
                    }
                }
            }
            return kept
        }

        private fun iou(a: Detection, b: Detection): Float {
            val ix1 = max(a.x1, b.x1)
            val iy1 = max(a.y1, b.y1)
            val ix2 = min(a.x2, b.x2)
            val iy2 = min(a.y2, b.y2)
            val iw = max(0f, ix2 - ix1)
            val ih = max(0f, iy2 - iy1)
            val inter = iw * ih
            if (inter <= 0f) return 0f
            val areaA = (a.x2 - a.x1) * (a.y2 - a.y1)
            val areaB = (b.x2 - b.x1) * (b.y2 - b.y1)
            return inter / (areaA + areaB - inter)
        }
    }
}
