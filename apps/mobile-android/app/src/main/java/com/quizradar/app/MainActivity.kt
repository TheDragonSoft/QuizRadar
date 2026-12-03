package com.quizradar.app

import android.content.Intent
import android.nfc.NfcAdapter
import android.os.Bundle
import android.view.View
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.lifecycleScope
import com.quizradar.app.analytics.AnalyticsManager
import com.quizradar.app.auth.OAuthManager
import com.quizradar.app.auth.OAuthRedirectResult
import com.quizradar.app.auth.OAuthTransactionStore
import com.quizradar.app.core.BackgroundScanWorker
import com.quizradar.app.core.QuizRadarEngine
import com.quizradar.app.feedback.BetaFeedbackController
import com.quizradar.app.feedback.BetaFeedbackHost
import com.quizradar.app.feedback.BetaFeedbackViewModel
import com.quizradar.app.glance.QuizRadarWidget
import com.quizradar.app.glance.TodayScheduleWidget
import com.quizradar.app.glance.WidgetUpdateWorker
import com.quizradar.app.notifications.ExamReminderWorker
import com.quizradar.app.notifications.NotificationHelper
import com.quizradar.app.ui.AppScaffold
import com.quizradar.app.ui.QuizRadarViewModel
import com.quizradar.app.ui.components.AmoledStarrySky
import com.quizradar.app.ui.share.ShareIngestParser
import com.quizradar.app.ui.theme.QuizRadarTheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private lateinit var engine: QuizRadarEngine
    private lateinit var viewModel: QuizRadarViewModel
    private lateinit var oauthManager: OAuthManager
    private lateinit var feedbackController: BetaFeedbackController
    private var activeFeedbackScreen: String = "Dashboard"
    private var isActivityResumed: Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        AnalyticsManager.init(this)
        enableEdgeToEdge()
        engine = QuizRadarEngine.create(this)
        // The pending PKCE transaction persists encrypted (never in
        // saveable UI state), so a callback returning through an Activity
        // recreation or process death still validates (audit A04).
        oauthManager = OAuthManager(transactionStore = OAuthTransactionStore(this))
        viewModel =
            ViewModelProvider(
                this,
                QuizRadarViewModel.provideFactory(
                    core = engine,
                    onStateMutated = {
                        lifecycleScope.launch(Dispatchers.IO) {
                            try {
                                QuizRadarWidget.refreshFromEngine(applicationContext, engine)
                            } catch (_: Exception) {
                            }
                        }
                    },
                    // Platform cleanup for "Reset All" (audit A05): invoked by
                    // the ViewModel only AFTER the transactional wipe + reload
                    // succeeded. Notification cancel (fast, main thread) then
                    // the rest off-thread: the pending OAuth transaction is
                    // dropped, the background scan is rescheduled from the
                    // now-emptied config and BOTH widgets are re-rendered
                    // from the emptied store.
                    onDataReset = {
                        feedbackController.resetFeedbackData()
                        NotificationHelper.cancelAllOwnedNotifications(applicationContext)
                        oauthManager.clearPendingState()
                        lifecycleScope.launch(Dispatchers.IO) {
                            try {
                                BackgroundScanWorker.rescheduleFromConfig(applicationContext, engine)
                            } catch (_: Exception) {
                            }
                            try {
                                QuizRadarWidget.refreshFromEngine(applicationContext, engine)
                                TodayScheduleWidget.refreshFromEngine(applicationContext, engine)
                            } catch (_: Exception) {
                            }
                        }
                    },
                ),
            )[QuizRadarViewModel::class.java]
        val feedbackViewModel =
            ViewModelProvider(
                this,
                BetaFeedbackViewModel.provideFactory(application),
            )[BetaFeedbackViewModel::class.java]
        feedbackController = feedbackViewModel.controller
        feedbackController.attachActivity(
            activity = this,
            currentScreenName = { activeFeedbackScreen },
            showMessage = { message -> viewModel.showToast(message) },
        )

        // Initialize background tasks and notification channels
        NotificationHelper.createNotificationChannels(this)
        WidgetUpdateWorker.schedule(this)
        ExamReminderWorker.schedule(this)
        // The background scan is an explicit opt-in (default OFF): the toggle
        // is read from the store (a native call - off the main thread) and the
        // periodic job is only enqueued when it is actually enabled.
        lifecycleScope.launch(Dispatchers.IO) {
            try {
                BackgroundScanWorker.rescheduleFromConfig(applicationContext, engine)
            } catch (_: Exception) {
            }
        }

        // The user's own OAuth client ids (Settings -> Sources) flow into the
        // manager as they load: a BYO id wins, a blank (or legacy placeholder)
        // one falls back to the shipped Google client id via the one central
        // resolver shared with the silent-refresh path (audit A03). Microsoft
        // keeps its honest placeholder - it still needs the user's own Azure
        // app id.
        lifecycleScope.launch {
            viewModel.googleClientId.collect {
                oauthManager.googleClientId = OAuthManager.resolveGoogleClientId(it)
            }
        }
        lifecycleScope.launch {
            viewModel.teamsClientId.collect {
                oauthManager.microsoftClientId = OAuthManager.resolveMicrosoftClientId(it)
            }
        }
        lifecycleScope.launch {
            viewModel.nfcReaderActive.collect {
                updateNfcReaderMode()
            }
        }

        handleIncomingIntent(intent)

        setContent {
            val betaFeedbackShakeEnabled by feedbackController.shakeEnabled.collectAsState()
            val betaFeedbackInboxItems by feedbackController.inboxItems.collectAsState()
            val betaFeedbackInboxLoadErrors by feedbackController.inboxLoadErrors.collectAsState()
            // The persisted appearance mode and the preferred dark scheme are
            // two orthogonal preferences: the mode decides whether a dark
            // scheme renders at all, and only then does the dark preference
            // pick Obsidian vs AMOLED. (AMOLED used to be encoded as a mode,
            // so any mode switch silently dropped it and System mode could
            // never reach the pure-black scheme at all.)
            val themeMode by viewModel.themeMode.collectAsState(initial = "system")
            val preferredDarkTheme by viewModel.preferredDarkTheme.collectAsState(initial = "obsidian")
            val dark = themeMode == "dark" || (themeMode == "system" && isSystemInDarkTheme())
            val isAmoled = dark && preferredDarkTheme == "amoled"
            QuizRadarTheme(
                darkTheme = dark,
                isAmoled = isAmoled,
            ) {
                Box(
                    modifier =
                        Modifier
                            .fillMaxSize()
                            .background(if (isAmoled) Color.Black else MaterialTheme.colorScheme.background),
                ) {
                    if (isAmoled) {
                        AmoledStarrySky(modifier = Modifier.fillMaxSize())
                    }
                    AppScaffold(
                        viewModel = viewModel,
                        onStartGoogleLogin = {
                            if (!oauthManager.isGoogleClientConfigured()) {
                                // Only reachable on builds whose saved id is a
                                // legacy placeholder: say what to do instead of
                                // opening a tab that dies on "client id not
                                // found".
                                viewModel.showToast(
                                    "This build has no usable Google client id - add one " +
                                        "in Settings -> Sources (an Android client for package " +
                                        "com.quizradar.app with your signing SHA-1).",
                                )
                            } else {
                                oauthManager.startGoogleLogin(this@MainActivity, engine)
                            }
                        },
                        onStartMicrosoftLogin = {
                            if (!oauthManager.isMicrosoftClientConfigured()) {
                                viewModel.showToast(
                                    "Microsoft sign-in needs your own Azure app id - add it in " +
                                        "Settings -> Sources (register the com.quizradar.app://" +
                                        "oauth/microsoft redirect).",
                                )
                            } else {
                                oauthManager.startMicrosoftLogin(this@MainActivity, engine)
                            }
                        },
                        onOpenSettings = {},
                        betaFeedbackAvailable = feedbackController.isAvailable,
                        betaFeedbackShakeEnabled = betaFeedbackShakeEnabled,
                        onBetaFeedbackShakeEnabledChange = feedbackController::setShakeEnabled,
                        onOpenBetaFeedback = { feedbackController.openFeedback("Settings") },
                        betaFeedbackInboxCount = betaFeedbackInboxItems.size,
                        betaFeedbackInboxHasErrors = betaFeedbackInboxLoadErrors.isNotEmpty(),
                        onOpenBetaFeedbackInbox = feedbackController::openInbox,
                        onActiveScreenChanged = { activeFeedbackScreen = it },
                    )
                    BetaFeedbackHost(controller = feedbackController)
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        isActivityResumed = true
        // Midnight rollover while backgrounded: due dates/countdowns must
        // recompute against the new day, not the stale snapshot.
        viewModel.onAppResumed()
        feedbackController.onResume()
        updateNfcReaderMode()
    }

    override fun onPause() {
        isActivityResumed = false
        updateNfcReaderMode()
        feedbackController.onPause()
        super.onPause()
    }

    private fun updateNfcReaderMode() {
        val adapter = NfcAdapter.getDefaultAdapter(this) ?: return
        val shouldEnable = isActivityResumed && viewModel.nfcReaderActive.value
        try {
            if (shouldEnable) {
                adapter.enableReaderMode(
                    this,
                    { tag -> viewModel.onNfcTagDiscovered(tag) },
                    NfcAdapter.FLAG_READER_NFC_A or NfcAdapter.FLAG_READER_SKIP_NDEF_CHECK,
                    null,
                )
            } else {
                adapter.disableReaderMode(this)
            }
        } catch (_: Exception) {
        }
    }

    override fun onDestroy() {
        feedbackController.detachActivity(this)
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent)
    }

    private fun handleIncomingIntent(intent: Intent?) {
        if (intent == null) return

        // 1. Share-Sheet Ingest: ACTION_SEND text/plain, application/json, image/*, or application/pdf
        if (intent.action == Intent.ACTION_SEND) {
            val mimeType = intent.type.orEmpty().substringBefore(';').trim().lowercase()
            if (mimeType == "application/json" || mimeType == "text/json") {
                @Suppress("DEPRECATION")
                val streamUri =
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(Intent.EXTRA_STREAM, android.net.Uri::class.java)
                    } else {
                        intent.getParcelableExtra(Intent.EXTRA_STREAM)
                    }
                val extraText = intent.getStringExtra(Intent.EXTRA_TEXT)
                if (streamUri != null) {
                    readBoundedJsonAndMerge(streamUri)
                } else if (!extraText.isNullOrBlank()) {
                    viewModel.mergeSharedSyncFile(extraText)
                }
                return
            }
            if (mimeType == "text/plain") {
                val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)
                val text = intent.getStringExtra(Intent.EXTRA_TEXT)
                viewModel.ingestSharedText(subject, text)
                return
            }
            if (mimeType == "application/octet-stream") {
                @Suppress("DEPRECATION")
                val streamUri =
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(Intent.EXTRA_STREAM, android.net.Uri::class.java)
                    } else {
                        intent.getParcelableExtra(Intent.EXTRA_STREAM)
                    }
                if (streamUri != null && streamUri.toString().lowercase().endsWith(".json")) {
                    readBoundedJsonAndMerge(streamUri)
                    return
                }
            }
            if (mimeType.startsWith("image/") || mimeType == "application/pdf") {
                @Suppress("DEPRECATION")
                val streamUri =
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(Intent.EXTRA_STREAM, android.net.Uri::class.java)
                    } else {
                        intent.getParcelableExtra(Intent.EXTRA_STREAM)
                    }
                if (streamUri != null) {
                    lifecycleScope.launch(Dispatchers.IO) {
                        val read =
                            com.quizradar.app.ui.SyllabusDocumentReader.readFromUris(
                                this@MainActivity,
                                listOf(streamUri),
                            )
                        val first = read.documents.firstOrNull()
                        if (first != null) {
                            viewModel.ingestSharedMedia(first.second, first.third, first.first)
                        } else {
                            viewModel.showToast(
                                read.errors.firstOrNull() ?: "Could not read shared attachment.",
                            )
                        }
                    }
                }
                return
            }
        }

        // 2. Custom-scheme PKCE OAuth or Pairing deep link
        val data = intent.data
        if (data != null && data.scheme == "com.quizradar.app") {
            // The redirect handler exchanges the code over the network and
            // writes the tokens into the Keystore-backed store - neither
            // belongs on the main thread.
            lifecycleScope.launch(Dispatchers.IO) {
                when (val res = oauthManager.handleRedirect(data, engine)) {
                    is OAuthRedirectResult.Success -> {
                        viewModel.showToast(
                            "Signed in with ${res.provider.replaceFirstChar { it.uppercase() }}",
                        )
                        viewModel.refreshState()
                        QuizRadarWidget.refreshFromEngine(this@MainActivity, engine)
                    }

                    is OAuthRedirectResult.Cancelled -> {
                        viewModel.showToast("Sign-in cancelled: ${res.message}")
                    }

                    is OAuthRedirectResult.Pairing -> {
                        viewModel.showToast("Desktop LAN pairing is disabled. Use Backup Export / Import.")
                    }

                    is OAuthRedirectResult.Error -> {
                        viewModel.showToast("OAuth error: ${res.error}")
                    }
                }
            }
            // Consume the redirect: `setIntent` keeps this URI on the activity,
            // and re-running `handleIncomingIntent` on recreation re-plays an
            // already-completed exchange into a false "state mismatch" toast.
            intent.data = null
            intent.action = null
            return
        }

        // 3. Serverless & Ephemeral LAN Peer Sync + Course Pack Deep Links (quizradar://pair?d=... | quizradar://course?d=... | quizradar://lan?...)
        if (data != null && data.scheme == "quizradar" && data.host == "pair") {
            viewModel.mergePeerSyncLink(data.toString())
            intent.data = null
            intent.action = null
            return
        }
        if (data != null && data.scheme == "quizradar" && data.host == "course") {
            viewModel.previewCoursePackLink(data.toString())
            intent.data = null
            intent.action = null
            return
        }
        if (data != null && data.scheme == "quizradar" && data.host == "lan") {
            viewModel.syncWithLanPairUri(data.toString())
            intent.data = null
            intent.action = null
            return
        }

        // 4. App Shortcuts & Deep Links (quizradar://action/...)
        if (data != null && data.scheme == "quizradar" && data.host == "action") {
            when (data.path) {
                "/feedback" -> {
                    val contentView = findViewById<View>(android.R.id.content)
                    if (contentView != null && contentView.width > 0 && contentView.height > 0) {
                        feedbackController.openFeedback("Quick actions")
                    } else {
                        // On cold start, wait until the first Compose frame is laid out before capturing.
                        window.decorView.post {
                            feedbackController.openFeedback("Quick actions")
                        }
                    }
                    // Do not replay a consumed tester shortcut after rotation.
                    intent.data = null
                    intent.action = null
                    return
                }

                "/add_event" -> {
                    viewModel.openCreateEventDraft(
                        ShareIngestParser.parse(null, null),
                    )
                }

                "/focus" -> {
                    viewModel.selectTab("Focus")
                }

                "/calendar" -> {
                    viewModel.selectTab("Calendar")
                }

                "/tasks" -> {
                    viewModel.selectTab("Tasks")
                }

                "/dashboard" -> {
                    viewModel.selectTab("Dashboard")
                }
            }
            val targetAssessmentId = data.getQueryParameter("id")
            if (!targetAssessmentId.isNullOrBlank()) {
                viewModel.openAssessmentDetail(targetAssessmentId)
            }
            return
        }

        // 4. Notification click with assessment payload
        val assessmentId = intent.getStringExtra("EXTRA_ASSESSMENT_ID")
        if (!assessmentId.isNullOrBlank()) {
            viewModel.openAssessmentDetail(assessmentId)
        }

        // 5. Glance Widget interaction
        if (intent.getBooleanExtra("EXTRA_FROM_WIDGET", false)) {
            AnalyticsManager.trackWidgetInteraction("launch_from_widget")
            intent.removeExtra("EXTRA_FROM_WIDGET")
        }
    }

    private fun readBoundedJsonAndMerge(streamUri: android.net.Uri) {
        lifecycleScope.launch(Dispatchers.IO) {
            val maxBytes = 32 * 1024 * 1024
            try {
                val bytes =
                    contentResolver.openInputStream(streamUri)?.use { input ->
                        val out = java.io.ByteArrayOutputStream()
                        val buf = ByteArray(8192)
                        var total = 0
                        while (true) {
                            val n = input.read(buf)
                            if (n <= 0) break
                            total += n
                            if (total > maxBytes) {
                                throw IllegalStateException("Sync JSON file exceeds 32 MB limit.")
                            }
                            out.write(buf, 0, n)
                        }
                        out.toByteArray()
                    }
                if (bytes == null || bytes.isEmpty()) {
                    viewModel.showToast("Could not read shared sync file.")
                } else {
                    viewModel.mergeSharedSyncFile(bytes.toString(Charsets.UTF_8))
                }
            } catch (e: Exception) {
                viewModel.showToast("Could not read shared sync file: ${e.message}")
            }
        }
    }
}
