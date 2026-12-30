package com.example.frontend

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    private val proofRequest = 7301
    private val maxProofBytes = 5 * 1024 * 1024
    private var pendingProof: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "healthcare/admin-proof")
            .setMethodCallHandler { call, result ->
                if (call.method != "pick") {
                    result.notImplemented()
                } else if (pendingProof != null) {
                    result.error("busy", null, null)
                } else {
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                        putExtra(
                            Intent.EXTRA_MIME_TYPES,
                            arrayOf("application/pdf", "image/jpeg", "image/png", "image/webp")
                        )
                    }
                    try {
                        pendingProof = result
                        startActivityForResult(intent, proofRequest)
                    } catch (_: Exception) {
                        pendingProof = null
                        result.error("picker_unavailable", null, null)
                    }
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != proofRequest) return
        val reply = pendingProof ?: return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pendingProof = null
            reply.success(null)
            return
        }
        Thread {
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { input ->
                    val output = ByteArrayOutputStream()
                    val buffer = ByteArray(8192)
                    while (true) {
                        val size = input.read(buffer)
                        if (size < 0) break
                        if (output.size() + size > maxProofBytes) throw IllegalArgumentException()
                        output.write(buffer, 0, size)
                    }
                    output.toByteArray()
                } ?: throw IllegalStateException()
                runOnUiThread {
                    pendingProof = null
                    reply.success(bytes)
                }
            } catch (_: Exception) {
                runOnUiThread {
                    pendingProof = null
                    reply.error("proof_unreadable", null, null)
                }
            }
        }.start()
    }
}
