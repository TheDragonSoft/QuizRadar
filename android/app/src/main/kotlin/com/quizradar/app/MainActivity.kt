package com.quizradar.app

import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val OAUTH_CHANNEL = "com.quizradar.app/oauth"
    }

    private var pendingOAuthResult: MethodChannel.Result? = null
    private var pendingScheme: String? = null
    private var browserLaunched = false
    private val mainHandler = Handler(Looper.getMainLooper())
    private var cancelRunnable: Runnable? = null

    private var ocrBridge: AndroidOcrBridge? = null
    private var shareBridge: ShareIntentBridge? = null
    private var widgetBridge: WidgetBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, OAUTH_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "launchAndAwaitRedirect" -> {
                        val authUrl = call.argument<String>("authUrl")
                        val scheme = call.argument<String>("scheme") ?: "com.quizradar.app"
                        if (authUrl.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "authUrl is required", null)
                            return@setMethodCallHandler
                        }
                        launchOAuthBrowser(authUrl, scheme, result)
                    }
                    else -> result.notImplemented()
                }
            }

        ocrBridge = AndroidOcrBridge(messenger)
        shareBridge = ShareIntentBridge(applicationContext, messenger)
        widgetBridge = WidgetBridge(applicationContext, messenger)

        // Capture cold-start Share Sheet intents (if any).
        shareBridge?.handleIntent(intent)
    }

    private fun launchOAuthBrowser(
        authUrl: String,
        scheme: String,
        result: MethodChannel.Result,
    ) {
        cancelPendingRunnable()
        pendingOAuthResult?.error(
            "CANCELLED",
            "Superseded by a new Google sign-in attempt.",
            null,
        )
        pendingOAuthResult = result
        pendingScheme = scheme
        browserLaunched = false

        try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(authUrl)).apply {
                addCategory(Intent.CATEGORY_BROWSABLE)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            browserLaunched = true
        } catch (e: Exception) {
            pendingOAuthResult = null
            pendingScheme = null
            browserLaunched = false
            result.error("LAUNCH_FAILED", "Could not open browser: ${e.message}", null)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.action == Intent.ACTION_SEND) {
            shareBridge?.handleIntent(intent)
            return
        }
        handleOAuthUri(intent.data)
    }

    override fun onResume() {
        super.onResume()
        if (intent?.action == Intent.ACTION_SEND) {
            shareBridge?.handleIntent(intent)
            return
        }
        if (handleOAuthUri(intent?.data)) {
            return
        }
        if (pendingOAuthResult != null && browserLaunched) {
            cancelPendingRunnable()
            val r = Runnable {
                val res = pendingOAuthResult
                if (res != null && browserLaunched) {
                    pendingOAuthResult = null
                    pendingScheme = null
                    browserLaunched = false
                    res.error("CANCELLED", "Google sign-in was cancelled.", null)
                }
            }
            cancelRunnable = r
            mainHandler.postDelayed(r, 450)
        }
    }

    override fun onDestroy() {
        cancelPendingRunnable()
        pendingOAuthResult?.error("CANCELLED", "Activity destroyed during sign-in.", null)
        pendingOAuthResult = null
        pendingScheme = null
        browserLaunched = false
        ocrBridge?.dispose()
        ocrBridge = null
        shareBridge?.dispose()
        shareBridge = null
        widgetBridge?.dispose()
        widgetBridge = null
        super.onDestroy()
    }

    private fun handleOAuthUri(uri: Uri?): Boolean {
        val expectedScheme = pendingScheme ?: return false
        val res = pendingOAuthResult ?: return false
        if (uri == null || uri.scheme != expectedScheme) {
            return false
        }
        val path = uri.path ?: ""
        if (!path.startsWith("/oauth")) {
            return false
        }
        cancelPendingRunnable()
        pendingOAuthResult = null
        pendingScheme = null
        browserLaunched = false
        intent?.data = null
        res.success(uri.toString())
        return true
    }

    private fun cancelPendingRunnable() {
        cancelRunnable?.let { mainHandler.removeCallbacks(it) }
        cancelRunnable = null
    }
}
