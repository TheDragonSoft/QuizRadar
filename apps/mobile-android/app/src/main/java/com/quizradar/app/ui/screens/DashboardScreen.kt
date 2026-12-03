package com.quizradar.app.ui.screens

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import com.quizradar.app.model.AppSnapshotModel
import com.quizradar.app.model.AssessmentModel
import com.quizradar.app.model.DailyStudyTaskModel
import com.quizradar.app.model.FeedConfigModel
import com.quizradar.app.ui.QuizRadarViewModel
import com.quizradar.app.ui.components.CompactSetupPanel
import com.quizradar.app.ui.components.CompactSetupStep
import com.quizradar.app.ui.components.ConflictBanner
import com.quizradar.app.ui.components.NextUpHeroCard
import com.quizradar.app.ui.components.StatusTag
import com.quizradar.app.ui.components.StudyRecommendationCard
import com.quizradar.app.ui.components.TimelineAssessmentRow
import com.quizradar.app.ui.extractTimePart
import com.quizradar.app.ui.formatIsoDateForDisplay
import com.quizradar.app.ui.icons.Icons
import com.quizradar.app.ui.theme.ChipLeadingCheck
import com.quizradar.app.ui.theme.CoursePalette
import com.quizradar.app.ui.theme.PillButtonContentPadding
import com.quizradar.app.ui.theme.PillButtonMinHeight
import com.quizradar.app.ui.theme.StatusColors
import com.quizradar.app.ui.theme.filledPill
import com.quizradar.app.ui.theme.quietCardBorder
import com.quizradar.app.ui.theme.quietCardColors
import com.quizradar.app.ui.theme.quietCardElevation
import com.quizradar.app.ui.theme.quietChipColors
import com.quizradar.app.ui.theme.tonalPill
import java.time.LocalDate

internal fun formatReadinessDisplay(
    totalTopicsCount: Int,
    completedTopicsCount: Int,
    readinessPercent: Int,
): Pair<String, String> {
    if (totalTopicsCount <= 0) {
        return "—" to "No study topics tracked yet"
    }
    val pct = readinessPercent.coerceIn(0, 100)
    val unit = if (totalTopicsCount == 1) "topic" else "topics"
    return "$pct%" to "$completedTopicsCount of $totalTopicsCount $unit mastered"
}

/**
 * The "Connected Sources" KPI counts the sources this device is really
 * connected to: the signed-in accounts (which let the on-device Gmail/
 * Classroom/Teams scans run) plus the enabled .ics feeds. The source labels
 * on the upcoming items say where the DATA came from (a backup import), which
 * is not a live connection; presenting them as "connected sources" claimed
 * accounts the phone does not have.
 *
 * `lastSynced` is the stamp the Rust core writes ONLY after a scan in which a
 * source really ran - shown verbatim, never fabricated for an empty scan.
 */
internal fun formatSourcesDisplay(
    feeds: List<FeedConfigModel>,
    sourcesCount: Map<String, Int>,
    accountsConnected: Int = 0,
    lastSynced: String? = null,
): Pair<String, String> {
    val connected = feeds.count { it.enabled } + accountsConnected
    val headline =
        when (connected) {
            0 -> "No sources connected"
            1 -> "1 source connected"
            else -> "$connected sources connected"
        }
    val base =
        when {
            connected == 0 -> "On-device engine ready — import backup or add events"
            accountsConnected > 0 -> {
                val feedCount = feeds.count { it.enabled }
                buildString {
                    append(
                        if (accountsConnected == 1) "1 account" else "$accountsConnected accounts",
                    )
                    if (feedCount > 0) {
                        append(" + $feedCount .ics feed${if (feedCount > 1) "s" else ""}")
                    }
                    append(" scan on this device")
                }
            }
            else -> "ICS feed${if (connected > 1) "s" else ""} fetched on this device"
        }
    val radarSources = sourcesCount.filter { it.value > 0 }.keys.sorted()
    val withRadar =
        if (radarSources.isEmpty()) {
            base
        } else {
            "$base — your radar holds items from ${radarSources.joinToString(", ")}"
        }
    val subtitle =
        if (lastSynced.isNullOrBlank()) {
            withRadar
        } else {
            "$withRadar · Last synced $lastSynced"
        }
    return headline to subtitle
}

private fun resolveDashboardCourseColorHex(
    courseId: String?,
    courseColorById: Map<String, String?>,
): String? {
    if (courseId.isNullOrBlank()) return null
    return courseColorById[courseId]
        ?: courseColorById.entries.firstOrNull { it.key.equals(courseId, ignoreCase = true) }?.value
}

/**
 * Returns true for unscheduled, topicless course notices (such as generic
 * email announcements that carry only the fallback `"Announced syllabus material..."`
 * line and no confirmed date). Separating these into an Announcements tab keeps
 * "What should I study now?" focused on concrete assessments.
 */
internal fun isGeneralAnnouncementNotice(
    dateIso: LocalDate?,
    topics: List<String>,
): Boolean =
    dateIso == null &&
        (topics.isEmpty() || topics.all { it.startsWith("Announced syllabus material", ignoreCase = true) })

private enum class DashboardTabSegment {
    RADAR,
    ANNOUNCEMENTS,
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun DashboardScreen(
    snapshot: AppSnapshotModel,
    viewModel: QuizRadarViewModel,
    onViewCalendar: () -> Unit,
    onOpenAccount: () -> Unit = {},
    onAddCourse: () -> Unit = {},
    onImportBackup: () -> Unit = {},
    onAddEvent: () -> Unit = {},
    onOpenSettings: () -> Unit = {},
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val isDark = MaterialTheme.colorScheme.background.luminance() < 0.5f

    val isRefreshing by viewModel.isRefreshing.collectAsState()
    val isScanning by viewModel.isScanning.collectAsState()
    val scanProgress by viewModel.scanProgress.collectAsState()
    val lastScanReport by viewModel.lastScanReport.collectAsState()
    val lastSyncedStamp by viewModel.lastSyncedStamp.collectAsState()
    val isConflictDismissed by viewModel.isConflictDismissed.collectAsState()
    val isSetupChecklistDismissed by viewModel.isSetupChecklistDismissed.collectAsState()
    val notifyExam24h by viewModel.notifyExam24h.collectAsState()
    val sourceFilter by viewModel.activeSourceFilter.collectAsState()
    val typeFilter by viewModel.activeTypeFilter.collectAsState()

    val hasNotificationPermission =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }

    // The permission answer is kept in local state as well, so the reminders
    // step flips to "done" the moment the student grants it (the launcher
    // result is the only event that tells us the answer changed).
    var notificationPermissionGranted by remember { mutableStateOf(false) }
    val notificationGranted = notificationPermissionGranted || hasNotificationPermission

    val notificationPermissionLauncher =
        rememberLauncherForActivityResult(
            contract = ActivityResultContracts.RequestPermission(),
        ) { isGranted ->
            notificationPermissionGranted = isGranted
            if (isGranted) {
                viewModel.setNotifyExam24h(true)
                viewModel.showToast("Exam reminders enabled")
            }
        }

    val isGoogleConnected by viewModel.googleConnected.collectAsState()
    val isMicrosoftConnected by viewModel.microsoftConnected.collectAsState()

    val coursesDone = snapshot.schedule.courses.isNotEmpty()
    val accountsConnected =
        (if (isGoogleConnected) 1 else 0) +
            (if (isMicrosoftConnected) 1 else 0)
    val feedsEnabled = snapshot.feeds.count { it.enabled }
    // A source is "done" when this phone can really scan something: a signed
    // in account and/or an enabled .ics feed.
    val sourcesDone = accountsConnected > 0 || feedsEnabled > 0
    val remindersDone = notificationGranted && notifyExam24h

    val dash = snapshot.dashboard
    val assessments = snapshot.assessments
    val completedTopics = snapshot.completedTopics
    val radarIsEmpty = assessments.isEmpty()
    val courseColorById =
        remember(snapshot.schedule.courses) {
            snapshot.schedule.courses.associate { it.id to it.color }
        }

    // Use the core's canonical `radar_order` (dated ascending first, undated
    // placeholders after) instead of SQLite row order where NULL dates led.
    val upcomingAssessments =
        dash.allUpcoming.ifEmpty { assessments.filter { it.isUpcoming } }
    val (announcementNotices, realAssessments) =
        remember(upcomingAssessments) {
            upcomingAssessments.partition { a -> isGeneralAnnouncementNotice(a.dateIso, a.topics) }
        }
    val actionableStudyRecs =
        remember(dash.studyRecommendations) {
            dash.studyRecommendations.filter { rec ->
                !isGeneralAnnouncementNotice(rec.dateIso, rec.topics.map { it.topic })
            }
        }
    var activeSegment by rememberSaveable { mutableStateOf(DashboardTabSegment.RADAR) }
    val filteredTimeline =
        realAssessments.filter { a ->
            if (sourceFilter != "ALL") {
                if (!a.source.equals(sourceFilter, ignoreCase = true) &&
                    !a.source.contains(sourceFilter, ignoreCase = true)
                ) {
                    return@filter false
                }
            }
            if (typeFilter == "UPCOMING") {
                if (!a.isUpcoming) return@filter false
            } else if (typeFilter != "ALL") {
                if (a.assessmentType != typeFilter) return@filter false
            }
            true
        }
    val typeChips =
        buildList {
            add("ALL")
            realAssessments
                .map { it.assessmentType }
                .filter { it.isNotBlank() }
                .distinct()
                .sorted()
                .forEach { add(it) }
            if (typeFilter != "ALL" && typeFilter !in this) add(typeFilter)
        }
    val sourceChips =
        buildList {
            add("ALL")
            realAssessments
                .map { it.source.trim() }
                .filter { it.isNotBlank() }
                .distinctBy { it.lowercase() }
                .sorted()
                .forEach { add(it) }
            if (sourceFilter != "ALL" && none { it.equals(sourceFilter, ignoreCase = true) }) {
                add(sourceFilter)
            }
        }
    val nextAssessment = dash.nextUp ?: realAssessments.firstOrNull()

    val weekCount = dash.upcomingThisWeek.size
    val hasTrackedTopics = dash.totalTopicsCount > 0
    val readinessPct = if (hasTrackedTopics) dash.readinessPercent.coerceIn(0, 100) else 0
    // The status colour rides the shield icon and the meter only; the
    // readiness number itself stays in ink so it is legible in every theme.
    val readinessColor =
        when {
            !hasTrackedTopics -> MaterialTheme.colorScheme.onSurfaceVariant
            readinessPct >= 80 -> StatusColors.success(isDark)
            readinessPct >= 50 -> StatusColors.warningBadge
            else -> MaterialTheme.colorScheme.error
        }
    val (readinessHeadline, readinessSubtitle) =
        formatReadinessDisplay(
            totalTopicsCount = dash.totalTopicsCount,
            completedTopicsCount = dash.completedTopicsCount,
            readinessPercent = dash.readinessPercent,
        )
    val (sourcesHeadline, sourcesSubtitle) =
        formatSourcesDisplay(snapshot.feeds, dash.sourcesCount, accountsConnected, lastSyncedStamp)
    val hasActiveSources = sourcesDone

    // ONE primary action, matching the step that actually blocks the student
    // (audit P3-4): no timetable -> add a course, no source -> connect one,
    // everything in place -> scan.
    val primaryActionLabel: String
    val primaryAction: () -> Unit
    when {
        !coursesDone -> {
            primaryActionLabel = "Add course"
            primaryAction = onAddCourse
        }
        !sourcesDone -> {
            primaryActionLabel = "Connect source"
            primaryAction = onOpenAccount
        }
        else -> {
            primaryActionLabel = "Scan now"
            primaryAction = { viewModel.runScan() }
        }
    }

    // Turning the reminders on needs the notification permission where the
    // platform asks for one; below Android 13 the permission always exists.
    val enableReminders: () -> Unit = {
        if (!notificationGranted) {
            notificationPermissionLauncher.launch(
                Manifest.permission.POST_NOTIFICATIONS,
            )
        } else {
            viewModel.setNotifyExam24h(true)
        }
    }

    val setupSteps =
        listOf(
            CompactSetupStep(
                icon = Icons.Outlined.School,
                label = "Course",
                status =
                    if (coursesDone) {
                        "Timetable added"
                    } else {
                        "Add your classes"
                    },
                done = coursesDone,
                actionLabel = if (coursesDone) null else "Add",
                onAction = if (coursesDone) null else onAddCourse,
            ),
            CompactSetupStep(
                icon = Icons.Outlined.RssFeed,
                label = "Source",
                status =
                    if (sourcesDone) {
                        "Scanning runs on this device"
                    } else {
                        "Connect Gmail, Teams, or a feed"
                    },
                done = sourcesDone,
                actionLabel = if (sourcesDone) null else "Connect",
                onAction = if (sourcesDone) null else onOpenAccount,
            ),
            CompactSetupStep(
                icon = Icons.Outlined.Notifications,
                label = "Reminders",
                status =
                    if (remindersDone) {
                        "Exam reminders are on"
                    } else {
                        "Enable exam reminders"
                    },
                done = remindersDone,
                actionLabel = if (remindersDone) null else "Enable",
                onAction = if (remindersDone) null else enableReminders,
            ),
        )
    val doneSetupCount = setupSteps.count { it.done }

    val setupPanel: @Composable () -> Unit = {
        CompactSetupPanel(
            steps = setupSteps,
            primaryActionLabel = primaryActionLabel,
            onPrimaryAction = primaryAction,
            onDismiss = { viewModel.dismissSetupChecklist() },
            dismissed = isSetupChecklistDismissed,
            // When the empty-timeline state card below owns the filled action,
            // the panel's button recedes to tonal - one filled pill per flow.
            primaryTonal = !radarIsEmpty && filteredTimeline.isEmpty(),
            compactBanner = !radarIsEmpty && doneSetupCount >= 1,
        )
    }

    PullToRefreshBox(
        isRefreshing = isRefreshing || isScanning,
        onRefresh = { viewModel.runScan() },
        modifier = modifier.fillMaxSize(),
    ) {
        LazyColumn(
            modifier =
                Modifier
                    .fillMaxSize()
                    .padding(horizontal = 20.dp),
            contentPadding = PaddingValues(bottom = 96.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            item { Spacer(modifier = Modifier.height(8.dp)) }

            // Empty radar: ONE compact setup panel (or a slim empty-state CTA
            // if dismissed — never a blank void or "Setup dismissed" tombstone).
            if (radarIsEmpty) {
                if (!isSetupChecklistDismissed) {
                    item { setupPanel() }
                } else {
                    item {
                        EmptyDashboardStateCard(
                            title = "Ready to build your radar",
                            desc =
                                "Add a course timetable or connect Gmail / Microsoft Teams " +
                                    "to start tracking quizzes and exams.",
                            icon = Icons.Outlined.School,
                            primaryButtonLabel = "Add Course",
                            onPrimaryClick = onAddCourse,
                            secondaryButtonLabel = "Connect Account",
                            onSecondaryClick = onOpenAccount,
                        )
                    }
                }
                if (isScanning || lastScanReport != null) {
                    item {
                        ScanSourcesCard(
                            isScanning = isScanning,
                            progress = scanProgress,
                            report = lastScanReport,
                            onScanNow = { viewModel.runScan() },
                        )
                    }
                }
                item {
                    // Escape hatches that also put real data on the radar.
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        TextButton(
                            onClick = onImportBackup,
                            modifier =
                                Modifier
                                    .weight(1f)
                                    .defaultMinSize(minHeight = 48.dp),
                        ) {
                            Text(
                                text = "Restore a backup",
                                style = MaterialTheme.typography.labelLarge,
                            )
                        }
                        TextButton(
                            onClick = onAddEvent,
                            modifier =
                                Modifier
                                    .weight(1f)
                                    .defaultMinSize(minHeight = 48.dp),
                        ) {
                            Text(
                                text = "Add an event",
                                style = MaterialTheme.typography.labelLarge,
                            )
                        }
                    }
                }
                return@LazyColumn
            }

            // Top segment switcher: Study Radar vs Announcements
            item {
                val trackShape = RoundedCornerShape(14.dp)
                val pillShape = RoundedCornerShape(10.dp)
                Row(
                    modifier =
                        Modifier
                            .fillMaxWidth()
                            .clip(trackShape)
                            .background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.55f))
                            .border(
                                width = 1.dp,
                                color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.45f),
                                shape = trackShape,
                            ).padding(4.dp),
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    DashboardTabSegment.entries.forEach { seg ->
                        val isSelected = activeSegment == seg
                        val label =
                            when (seg) {
                                DashboardTabSegment.RADAR -> "Study Radar"
                                DashboardTabSegment.ANNOUNCEMENTS ->
                                    if (announcementNotices.isEmpty()) {
                                        "Announcements"
                                    } else {
                                        "Announcements (${announcementNotices.size})"
                                    }
                            }
                        Box(
                            modifier =
                                Modifier
                                    .weight(1f)
                                    .defaultMinSize(minHeight = 40.dp)
                                    .clip(pillShape)
                                    .background(
                                        if (isSelected) {
                                            MaterialTheme.colorScheme.primary
                                        } else {
                                            Color.Transparent
                                        },
                                    ).selectable(
                                        selected = isSelected,
                                        role = Role.Tab,
                                        onClick = { activeSegment = seg },
                                    ),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                text = label,
                                style = MaterialTheme.typography.labelLarge,
                                fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Medium,
                                color =
                                    if (isSelected) {
                                        MaterialTheme.colorScheme.onPrimary
                                    } else {
                                        MaterialTheme.colorScheme.onSurfaceVariant
                                    },
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
            }

            if (activeSegment == DashboardTabSegment.ANNOUNCEMENTS) {
                if (announcementNotices.isEmpty()) {
                    item {
                        EmptyDashboardStateCard(
                            title = "No unscheduled notices",
                            desc =
                                "Course notices without a confirmed date or topic list appear here, " +
                                    "keeping your Study Radar focused on scheduled exams and tasks.",
                            icon = Icons.Outlined.Email,
                            primaryButtonLabel = "Scan now",
                            onPrimaryClick = { viewModel.runScan() },
                            secondaryButtonLabel = "Back to Study Radar",
                            onSecondaryClick = { activeSegment = DashboardTabSegment.RADAR },
                        )
                    }
                } else {
                    item {
                        Column(modifier = Modifier.fillMaxWidth()) {
                            Text(
                                text = "Course Announcements",
                                style = MaterialTheme.typography.titleMedium,
                                color = MaterialTheme.colorScheme.onSurface,
                            )
                            Spacer(modifier = Modifier.height(4.dp))
                            Text(
                                text = "Unscheduled notices — tap one to assign a course or set a date.",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                    itemsIndexed(announcementNotices, key = { _, notice -> notice.id }) { _, notice ->
                        AnnouncementNoticeCard(
                            notice = notice,
                            courseColorHex =
                                resolveDashboardCourseColorHex(
                                    notice.courseId,
                                    courseColorById,
                                ),
                            onClick = { viewModel.openAssessmentDetail(notice.id) },
                        )
                    }
                }
                item { Spacer(modifier = Modifier.height(16.dp)) }
                return@LazyColumn
            }

            // Next Up hero — the desktop radar card (gradient + starfield sky).
            item {
                val nextUp = dash.nextUp
                NextUpHeroCard(
                    assessment = nextUp,
                    isDark = isDark,
                    onOpen = nextUp?.let { a -> { viewModel.openAssessmentDetail(a.id) } },
                )
            }

            // Conflict Banner (compact summary by default, expandable inline)
            item {
                ConflictBanner(
                    alerts = dash.conflictAlerts,
                    customEvents = snapshot.customEvents,
                    isDismissed = isConflictDismissed,
                    onScheduleStudyBlocks = { id -> viewModel.scheduleStudyBlocks(id) },
                    onViewCalendar = onViewCalendar,
                    onDismiss = { viewModel.dismissConflicts() },
                )
            }

            // WHAT SHOULD I STUDY NOW? — prioritized above secondary setup
            // prompts so study actions stay cleanly above the fold.
            if (actionableStudyRecs.isNotEmpty()) {
                item {
                    Column(modifier = Modifier.fillMaxWidth()) {
                        Text(
                            text = "What should I study now?",
                            style = MaterialTheme.typography.titleMedium,
                            color = MaterialTheme.colorScheme.onSurface,
                        )
                        Spacer(modifier = Modifier.height(8.dp))
                        Text(
                            text = "Pick a topic to work on — a tick saves straight away.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
                itemsIndexed(
                    actionableStudyRecs,
                    key = { _, rec -> "${rec.assessmentId}::${rec.title}" },
                ) { index, rec ->
                    StudyRecommendationCard(
                        index = index + 1,
                        recommendation = rec,
                        completedTopicsMap = completedTopics,
                        onToggleTopic = { key, done -> viewModel.toggleTopic(key, done) },
                        courseColorHex = CoursePalette.hexFromCourses(rec.courseId, courseColorById) ?: rec.color,
                        onClick = {
                            val topic =
                                rec.topics.firstOrNull { !it.completed }?.topic
                                    ?: rec.topics.firstOrNull()?.topic
                            if (topic != null) {
                                viewModel.openPomodoro(rec.assessmentId, topic)
                                viewModel.selectTab("Focus")
                            } else {
                                viewModel.openAssessmentDetail(rec.assessmentId)
                            }
                        },
                    )
                }
            }

            // TODAY — the study tasks the core planned for today.
            val todayGroup = snapshot.tasks.days.firstOrNull { it.isToday }
            if (todayGroup != null && todayGroup.tasks.isNotEmpty()) {
                item {
                    TodayStudyStrip(
                        tasks = todayGroup.tasks,
                        onOpenTask = { task ->
                            viewModel.openPomodoro(task.assessmentId, task.topic)
                            viewModel.selectTab("Focus")
                        },
                    )
                }
            }

            // Compact setup nudge — slim banner when >= 1 step is done.
            if (!isSetupChecklistDismissed && doneSetupCount < setupSteps.size) {
                item { setupPanel() }
            }

            // Live scan card: per-source progress while running, and outcomes afterwards.
            if (isScanning || lastScanReport != null) {
                item {
                    ScanSourcesCard(
                        isScanning = isScanning,
                        progress = scanProgress,
                        report = lastScanReport,
                        onScanNow = { viewModel.runScan() },
                    )
                }
            }

            // NEXT ASSESSMENT — only shown when it adds info not already in NextUpHeroCard.
            if (nextAssessment != null && nextAssessment.id != dash.nextUp?.id) {
                item {
                    Column(modifier = Modifier.fillMaxWidth()) {
                        Text(
                            text = "Next assessment",
                            style = MaterialTheme.typography.titleMedium,
                            color = MaterialTheme.colorScheme.onSurface,
                        )
                        Spacer(modifier = Modifier.height(8.dp))
                        NextAssessmentCard(
                            assessment = nextAssessment,
                            onOpen = { assessment -> viewModel.openAssessmentDetail(assessment.id) },
                        )
                    }
                }
            }

            // OVERVIEW: KPI cards 2x2 grid
            item {
                Column(
                    modifier = Modifier.fillMaxWidth(),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Text(
                        text = "Overview",
                        style = MaterialTheme.typography.titleMedium,
                        color = MaterialTheme.colorScheme.onSurface,
                    )
                    // Row 1: Upcoming (7 Days) & Exams Ahead
                    Row(
                        modifier = Modifier.fillMaxWidth().height(IntrinsicSize.Max),
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        KpiCard(
                            label = "Upcoming (7 Days)",
                            value =
                                if (weekCount == 1) {
                                    "1 assessment"
                                } else {
                                    "$weekCount assessments"
                                },
                            support =
                                if (weekCount > 0) {
                                    "Scheduled within upcoming 7 days"
                                } else {
                                    "Nothing scheduled in the next 7 days"
                                },
                            icon = Icons.Outlined.CalendarToday,
                            iconTint = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.weight(1f).fillMaxHeight(),
                        ) {
                            if (dash.examTypeCounts.isNotEmpty()) {
                                FlowRow(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                                    verticalArrangement = Arrangement.spacedBy(6.dp),
                                ) {
                                    dash.examTypeCounts.forEach { (type, count) ->
                                        StatusTag(
                                            text = "$type ($count)",
                                            containerColor = MaterialTheme.colorScheme.surfaceVariant,
                                            contentColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                            tabular = true,
                                        )
                                    }
                                }
                            }
                        }

                        // KPI 1b: Exams Ahead (midterms + finals among upcoming)
                        val examsAhead =
                            dash.allUpcoming.count {
                                it.assessmentType.contains("Midterm", ignoreCase = true) ||
                                    it.assessmentType.contains("Final", ignoreCase = true)
                            }
                        KpiCard(
                            label = "Exams ahead",
                            value =
                                if (examsAhead == 1) {
                                    "1 exam"
                                } else {
                                    "$examsAhead exams"
                                },
                            support =
                                if (examsAhead > 0) {
                                    "Midterm & final exams on the radar"
                                } else {
                                    "No upcoming exams"
                                },
                            icon = Icons.Outlined.School,
                            iconTint = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.weight(1f).fillMaxHeight(),
                        )
                    }

                    // Row 2: Exam Readiness & Connected Sources
                    Row(
                        modifier = Modifier.fillMaxWidth().height(IntrinsicSize.Max),
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        // KPI 2: Exam Readiness (Honest when totalTopicsCount == 0)
                        KpiCard(
                            label = "Overall Readiness",
                            value = readinessHeadline,
                            support = readinessSubtitle,
                            icon = Icons.Outlined.Shield,
                            iconTint = readinessColor,
                            modifier = Modifier.weight(1f).fillMaxHeight(),
                        ) {
                            if (hasTrackedTopics) {
                                LinearProgressIndicator(
                                    progress = { (readinessPct / 100f).coerceIn(0f, 1f) },
                                    modifier =
                                        Modifier
                                            .fillMaxWidth()
                                            .height(6.dp)
                                            .clip(CircleShape),
                                    color = readinessColor,
                                    trackColor = MaterialTheme.colorScheme.surfaceVariant,
                                    drawStopIndicator = {},
                                    gapSize = 0.dp,
                                )
                            }
                        }

                        // KPI 3: Sync & Sources (Honest when 0 sources exist)
                        KpiCard(
                            label = "Connected Sources",
                            value = sourcesHeadline,
                            support = sourcesSubtitle,
                            icon =
                                if (hasActiveSources) {
                                    Icons.Outlined.CheckCircle
                                } else {
                                    Icons.Outlined.RadioButtonUnchecked
                                },
                            iconTint =
                                if (hasActiveSources) {
                                    StatusColors.success(isDark)
                                } else {
                                    MaterialTheme.colorScheme.onSurfaceVariant
                                },
                            modifier = Modifier.weight(1f).fillMaxHeight(),
                        )
                    }
                }
            }

            // Upcoming assessments — starts at the genuinely upcoming items and
            // narrows by type and source. Both filters are visible now; the
            // type filter used to be consumed without any control (audit A12).
            item {
                Column(modifier = Modifier.fillMaxWidth()) {
                    Text(
                        text = "Upcoming Assessments",
                        style = MaterialTheme.typography.titleMedium,
                        color = MaterialTheme.colorScheme.onSurface,
                    )
                    Spacer(modifier = Modifier.height(8.dp))
                    Text(
                        text = "Filter by type",
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(modifier = Modifier.height(8.dp))
                    FlowRow(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        typeChips.forEach { type ->
                            DashboardFilterChip(
                                label = if (type == "ALL") "All types" else type,
                                selected = typeFilter == type,
                                onClick = { viewModel.setActiveTypeFilter(type) },
                            )
                        }
                    }
                    Spacer(modifier = Modifier.height(12.dp))
                    Text(
                        text = "Filter by source",
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(modifier = Modifier.height(8.dp))
                    FlowRow(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        sourceChips.forEach { src ->
                            DashboardFilterChip(
                                label = if (src == "ALL") "All sources" else src,
                                selected =
                                    if (src == "ALL") {
                                        sourceFilter == "ALL"
                                    } else {
                                        sourceFilter.equals(src, ignoreCase = true)
                                    },
                                onClick = { viewModel.setActiveSourceFilter(src) },
                            )
                        }
                    }
                }
            }

            if (filteredTimeline.isEmpty()) {
                item {
                    if (snapshot.schedule.courses.isEmpty()) {
                        EmptyDashboardStateCard(
                            title = "Add your timetable",
                            desc =
                                "QuizRadar needs your weekly class schedule to cross-reference " +
                                    "announcements and pin exam dates.",
                            icon = Icons.Outlined.School,
                            primaryButtonLabel = "Add course",
                            onPrimaryClick = onAddCourse,
                            secondaryButtonLabel = "Restore a backup",
                            onSecondaryClick = onImportBackup,
                        )
                    } else if (sourceFilter != "ALL" || typeFilter != "ALL") {
                        EmptyDashboardStateCard(
                            title = "No assessments match these filters",
                            desc =
                                "Nothing upcoming fits the current type and source filters. " +
                                    "Clear them to see the rest of your radar.",
                            icon = Icons.Outlined.Search,
                            primaryButtonLabel = "Clear filters",
                            onPrimaryClick = {
                                viewModel.setActiveSourceFilter("ALL")
                                viewModel.setActiveTypeFilter("ALL")
                            },
                            secondaryButtonLabel = "Add an event",
                            onSecondaryClick = onAddEvent,
                        )
                    } else {
                        EmptyDashboardStateCard(
                            title = "Nothing upcoming right now",
                            desc =
                                "Your radar holds no upcoming assessment. Pull down to scan " +
                                    "again, or add an event manually.",
                            icon = Icons.Outlined.Event,
                            primaryButtonLabel = "Scan now",
                            onPrimaryClick = { viewModel.runScan() },
                            secondaryButtonLabel = "Add an event",
                            onSecondaryClick = onAddEvent,
                        )
                    }
                }
            } else {
                itemsIndexed(filteredTimeline, key = { _, assessment -> assessment.id }) { _, assessment ->
                    TimelineAssessmentRow(
                        assessment = assessment,
                        courseColorHex =
                            resolveDashboardCourseColorHex(
                                assessment.courseId,
                                courseColorById,
                            ),
                        onClick = { viewModel.openAssessmentDetail(assessment.id) },
                    )
                }
            }

            item { Spacer(modifier = Modifier.height(16.dp)) }
        }
    }
}

/**
 * One KPI instrument: the label and the value in ink, the accent reserved for
 * the icon and (where the value is a progress) the meter underneath.
 */
@Composable
private fun KpiCard(
    label: String,
    value: String,
    support: String,
    icon: ImageVector,
    iconTint: Color,
    modifier: Modifier = Modifier,
    footer: (@Composable () -> Unit)? = null,
) {
    Card(
        shape = MaterialTheme.shapes.medium,
        colors = CardDefaults.quietCardColors(),
        elevation = CardDefaults.quietCardElevation(),
        border = CardDefaults.quietCardBorder(),
        modifier = modifier,
    ) {
        Column(modifier = Modifier.padding(16.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.Top,
            ) {
                Text(
                    text = label,
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.weight(1f),
                )
                Icon(
                    imageVector = icon,
                    contentDescription = null,
                    tint = iconTint,
                    modifier = Modifier.size(16.dp),
                )
            }
            Spacer(modifier = Modifier.height(8.dp))
            Text(
                text = value,
                style =
                    MaterialTheme.typography.titleLarge.copy(
                        fontFeatureSettings = "tnum",
                    ),
                color = MaterialTheme.colorScheme.onSurface,
            )
            Spacer(modifier = Modifier.height(4.dp))
            Text(
                text = support,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            footer?.let {
                Spacer(modifier = Modifier.height(8.dp))
                it()
            }
        }
    }
}

/**
 * A filter chip that tells TalkBack it is selected: the leading check icon
 * carries the state as well, so the choice never rests on colour alone.
 */
@Composable
private fun DashboardFilterChip(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    FilterChip(
        selected = selected,
        onClick = onClick,
        label = {
            Text(
                text = label,
                style = MaterialTheme.typography.labelMedium,
            )
        },
        leadingIcon = { if (selected) ChipLeadingCheck() },
        colors = FilterChipDefaults.quietChipColors(),
        modifier = modifier.defaultMinSize(minHeight = 48.dp),
    )
}

@Composable
private fun EmptyDashboardStateCard(
    title: String,
    desc: String,
    icon: ImageVector,
    primaryButtonLabel: String,
    onPrimaryClick: () -> Unit,
    secondaryButtonLabel: String,
    onSecondaryClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Card(
        shape = MaterialTheme.shapes.medium,
        colors = CardDefaults.quietCardColors(),
        elevation = CardDefaults.quietCardElevation(),
        border = CardDefaults.quietCardBorder(),
        modifier = modifier.fillMaxWidth(),
    ) {
        Column(modifier = Modifier.padding(24.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(
                    modifier =
                        Modifier
                            .size(56.dp)
                            .clip(CircleShape)
                            .background(MaterialTheme.colorScheme.primaryContainer),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = icon,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.size(28.dp),
                    )
                }
                Spacer(modifier = Modifier.width(16.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = title,
                        style = MaterialTheme.typography.titleMedium,
                        color = MaterialTheme.colorScheme.onSurface,
                    )
                    Spacer(modifier = Modifier.height(8.dp))
                    Text(
                        text = desc,
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
            Spacer(modifier = Modifier.height(16.dp))
            Button(
                onClick = onPrimaryClick,
                colors = ButtonDefaults.filledPill(),
                contentPadding = PillButtonContentPadding,
                modifier =
                    Modifier
                        .fillMaxWidth()
                        .defaultMinSize(minHeight = PillButtonMinHeight),
            ) {
                Text(
                    text = primaryButtonLabel,
                    style = MaterialTheme.typography.labelLarge,
                )
            }
            Spacer(modifier = Modifier.height(8.dp))
            FilledTonalButton(
                onClick = onSecondaryClick,
                colors = ButtonDefaults.tonalPill(),
                contentPadding = PillButtonContentPadding,
                modifier =
                    Modifier
                        .fillMaxWidth()
                        .defaultMinSize(minHeight = PillButtonMinHeight),
            ) {
                Text(
                    text = secondaryButtonLabel,
                    style = MaterialTheme.typography.labelLarge,
                )
            }
        }
    }
}

/**
 * The live scan card. While the core runs, it shows the REAL per-source
 * pulses (source, stage, found/done counts). Between runs it shows the last
 * report's per-source outcomes - Ran / Skipped (reason) / Failed (error)
 * verbatim, and the honest new/updated counts. There is deliberately no
 * Cancel button: the core exposes no mid-scan cancel, and faking one would
 * violate the honesty doctrine.
 */
@Composable
private fun ScanSourcesCard(
    isScanning: Boolean,
    progress: List<com.quizradar.app.ui.ScanSourceProgress>,
    report: com.quizradar.app.model.SyncReportModel?,
    onScanNow: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Card(
        shape = MaterialTheme.shapes.medium,
        colors = CardDefaults.quietCardColors(),
        elevation = CardDefaults.quietCardElevation(),
        border = CardDefaults.quietCardBorder(),
        modifier = modifier.fillMaxWidth(),
    ) {
        Column(modifier = Modifier.padding(16.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = if (isScanning) "Scanning sources…" else "Last scan result",
                    style = MaterialTheme.typography.titleMedium,
                    color = MaterialTheme.colorScheme.onSurface,
                )
                if (isScanning) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(16.dp),
                        strokeWidth = 2.dp,
                        color = MaterialTheme.colorScheme.primary,
                    )
                } else {
                    Text(
                        text =
                            buildString {
                                if (report != null) {
                                    append("${report.totalNew} new · ${report.totalUpdated} updated")
                                }
                            },
                        style =
                            MaterialTheme.typography.bodySmall.copy(
                                fontFeatureSettings = "tnum",
                            ),
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }

            Spacer(modifier = Modifier.height(12.dp))

            val rows: List<Triple<String, String, Boolean>> =
                if (isScanning) {
                    progress.map { row ->
                        val counts =
                            if (row.done > 0 || row.found > 0) "${row.done}/${row.found}" else ""
                        Triple(
                            row.name,
                            listOf(row.stage, counts)
                                .filter { it.isNotBlank() }
                                .joinToString(" · "),
                            false,
                        )
                    }
                } else {
                    report?.perSource.orEmpty().map { row ->
                        val formattedDetail = row.detail?.let { formatScanDetail(it) }
                        val status =
                            when (row.status) {
                                "ran" -> "ran · found ${row.found}"
                                "failed" -> "failed${formattedDetail?.let { ": $it" } ?: ""}"
                                else -> "skipped${formattedDetail?.let { ": $it" } ?: ""}"
                            }
                        Triple(row.name, status, row.status == "failed")
                    }
                }

            if (rows.isEmpty()) {
                Text(
                    text =
                        if (isScanning) {
                            "Waiting for the first source to report…"
                        } else {
                            "No scan has run yet on this device."
                        },
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            } else {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    rows.forEach { (name, status, isError) ->
                        val rowShape = RoundedCornerShape(10.dp)
                        val rowBg =
                            if (isError) {
                                MaterialTheme.colorScheme.errorContainer.copy(alpha = 0.28f)
                            } else {
                                MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.35f)
                            }
                        val rowBorder =
                            if (isError) {
                                MaterialTheme.colorScheme.error.copy(alpha = 0.42f)
                            } else {
                                MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.38f)
                            }
                        Column(
                            modifier =
                                Modifier
                                    .fillMaxWidth()
                                    .clip(rowShape)
                                    .background(rowBg)
                                    .border(1.dp, rowBorder, rowShape)
                                    .padding(horizontal = 12.dp, vertical = 10.dp),
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(
                                    text = name,
                                    style = MaterialTheme.typography.titleSmall,
                                    color = MaterialTheme.colorScheme.onSurface,
                                )
                                if (isError) {
                                    StatusTag(
                                        text = "FAILED",
                                        containerColor = MaterialTheme.colorScheme.error.copy(alpha = 0.2f),
                                        contentColor = MaterialTheme.colorScheme.error,
                                    )
                                }
                            }
                            Text(
                                text = status,
                                style = MaterialTheme.typography.bodySmall,
                                color =
                                    if (isError) {
                                        MaterialTheme.colorScheme.onErrorContainer
                                    } else {
                                        MaterialTheme.colorScheme.onSurfaceVariant
                                    },
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                    }
                }
            }

            if (!isScanning) {
                Spacer(modifier = Modifier.height(16.dp))
                Button(
                    onClick = onScanNow,
                    colors = ButtonDefaults.filledPill(),
                    contentPadding = PillButtonContentPadding,
                    modifier =
                        Modifier
                            .fillMaxWidth()
                            .defaultMinSize(minHeight = PillButtonMinHeight),
                ) {
                    Text(
                        text = "Scan now",
                        style = MaterialTheme.typography.labelLarge,
                    )
                }
            }
        }
    }
}

private fun formatScanDetail(detail: String): String {
    val cleanDetail =
        detail.replace(Regex("\\s*\\(HTTP\\s+401\\)", RegexOption.IGNORE_CASE), " · HTTP 401")
    return if (detail.contains("401", ignoreCase = true) ||
        detail.contains("unauthorized", ignoreCase = true)
    ) {
        "Session expired — sign in again ($cleanDetail)"
    } else {
        detail
    }
}

/**
 * The Today strip: the study tasks the core planned for today, as one row
 * of tappable cards. A card opens Focus with that task preselected; the
 * counts come straight from the payload, never from a guess.
 */
@Composable
private fun TodayStudyStrip(
    tasks: List<DailyStudyTaskModel>,
    onOpenTask: (DailyStudyTaskModel) -> Unit,
    modifier: Modifier = Modifier,
) {
    val pending = tasks.filter { !it.completed }
    Card(
        shape = MaterialTheme.shapes.medium,
        colors = CardDefaults.quietCardColors(),
        elevation = CardDefaults.quietCardElevation(),
        border = CardDefaults.quietCardBorder(),
        modifier = modifier.fillMaxWidth(),
    ) {
        Column(modifier = Modifier.padding(16.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = "Today",
                    style = MaterialTheme.typography.titleMedium,
                    color = MaterialTheme.colorScheme.onSurface,
                )
                Text(
                    text =
                        if (pending.isEmpty()) {
                            "All planned tasks done"
                        } else {
                            "${pending.size} to study"
                        },
                    style =
                        MaterialTheme.typography.labelMedium.copy(
                            fontFeatureSettings = "tnum",
                        ),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Spacer(modifier = Modifier.height(8.dp))
            if (pending.isEmpty()) {
                Text(
                    text = "Everything the core planned for today is done.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            } else {
                Row(
                    modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    pending.forEach { task ->
                        Column(
                            modifier =
                                Modifier
                                    .widthIn(min = 176.dp, max = 248.dp)
                                    .defaultMinSize(minHeight = 48.dp)
                                    .clip(MaterialTheme.shapes.extraSmall)
                                    .background(MaterialTheme.colorScheme.surfaceVariant)
                                    .clickable(role = Role.Button) { onOpenTask(task) }
                                    .padding(horizontal = 12.dp, vertical = 8.dp),
                        ) {
                            Text(
                                text = task.topic,
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurface,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                text = task.courseName ?: task.assessmentTitle,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
            }
        }
    }
}

/**
 * The next genuinely upcoming assessment, with a direct way into its detail
 * sheet. Every field comes from the core: a missing room stays "—".
 */
@Composable
private fun NextAssessmentCard(
    assessment: AssessmentModel?,
    onOpen: (AssessmentModel) -> Unit,
    modifier: Modifier = Modifier,
) {
    Card(
        shape = MaterialTheme.shapes.medium,
        colors = CardDefaults.quietCardColors(),
        elevation = CardDefaults.quietCardElevation(),
        border = CardDefaults.quietCardBorder(),
        modifier = modifier.fillMaxWidth(),
    ) {
        if (assessment == null) {
            Text(
                text = "Nothing upcoming on your radar right now.",
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier =
                    Modifier
                        .fillMaxWidth()
                        .padding(16.dp),
            )
        } else {
            Column(modifier = Modifier.padding(16.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text =
                            listOfNotNull(
                                assessment.courseName ?: assessment.courseId,
                                assessment.assessmentType.takeIf { it.isNotBlank() },
                            ).joinToString(" · "),
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.weight(1f),
                    )
                    TextButton(
                        onClick = { onOpen(assessment) },
                        modifier = Modifier.defaultMinSize(minHeight = 48.dp),
                    ) {
                        Text(
                            text = "Details",
                            style = MaterialTheme.typography.labelLarge,
                        )
                    }
                }
                Text(
                    text = assessment.title,
                    style = MaterialTheme.typography.titleMedium,
                    color = MaterialTheme.colorScheme.onSurface,
                )
                Spacer(modifier = Modifier.height(8.dp))
                Text(
                    text =
                        buildString {
                            append(formatIsoDateForDisplay(assessment.dateIso?.toString()) ?: "Undated")
                            extractTimePart(assessment.displayTime)?.let { time ->
                                append(" · ")
                                append(time)
                            }
                            append(" · Room: ")
                            append(assessment.room?.takeIf { it.isNotBlank() } ?: "—")
                        },
                    style =
                        MaterialTheme.typography.bodySmall.copy(
                            fontFeatureSettings = "tnum",
                        ),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}

@Composable
private fun AnnouncementNoticeCard(
    notice: AssessmentModel,
    courseColorHex: String?,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val isDark = MaterialTheme.colorScheme.background.luminance() < 0.5f
    val palette = CoursePalette.get(notice.courseId, courseColorHex)
    val courseTextColor = CoursePalette.textOnSurface(notice.courseId, isDark, courseColorHex)
    val courseLabel = notice.courseName?.takeIf { it.isNotBlank() } ?: notice.courseId ?: "General"

    Card(
        onClick = onClick,
        shape = MaterialTheme.shapes.medium,
        colors = CardDefaults.quietCardColors(),
        elevation = CardDefaults.quietCardElevation(),
        border = CardDefaults.quietCardBorder(),
        modifier = modifier.fillMaxWidth(),
    ) {
        Column(modifier = Modifier.padding(16.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(
                    modifier = Modifier.weight(1f),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(
                        modifier =
                            Modifier
                                .size(8.dp)
                                .clip(MaterialTheme.shapes.small)
                                .background(palette.color),
                    )
                    Spacer(modifier = Modifier.width(8.dp))
                    Text(
                        text = courseLabel,
                        style = MaterialTheme.typography.labelMedium,
                        color = courseTextColor,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false),
                    )
                }
                Spacer(modifier = Modifier.width(8.dp))
                StatusTag(
                    text = notice.source,
                    containerColor = MaterialTheme.colorScheme.surfaceVariant,
                    contentColor = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Spacer(modifier = Modifier.height(8.dp))
            Text(
                text = notice.title,
                style = MaterialTheme.typography.titleMedium,
                color = MaterialTheme.colorScheme.onSurface,
            )
            Spacer(modifier = Modifier.height(4.dp))
            Text(
                text = "Date not confirmed · Tap to set a date or assign course",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
