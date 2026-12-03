package com.quizradar.app.ui

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DrawerValue
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalDrawerSheet
import androidx.compose.material3.ModalNavigationDrawer
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.NavigationDrawerItem
import androidx.compose.material3.NavigationDrawerItemDefaults
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.NavigationRailItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.rememberDrawerState
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.invisibleToUser
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.quizradar.app.ui.components.AccountSheet
import com.quizradar.app.ui.components.AddActionMenuSheet
import com.quizradar.app.ui.components.CoursePackImportDialog
import com.quizradar.app.ui.components.CoursePackShareDialog
import com.quizradar.app.ui.components.HelpSheet
import com.quizradar.app.ui.components.ManualAssessmentSheet
import com.quizradar.app.ui.components.QuizRadarLogo
import com.quizradar.app.ui.components.SearchSheet
import com.quizradar.app.ui.components.SyllabusImportAppliedDialog
import com.quizradar.app.ui.components.SyllabusImportErrorDialog
import com.quizradar.app.ui.components.SyllabusImportPreviewDialog
import com.quizradar.app.ui.components.SyllabusImportWorkingDialog
import com.quizradar.app.ui.detail.AssessmentDetailSheet
import com.quizradar.app.ui.detail.CourseEditorSheet
import com.quizradar.app.ui.detail.CreateEventSheet
import com.quizradar.app.ui.detail.buildUnlinkedCourseCodeOptions
import com.quizradar.app.ui.icons.Icons
import com.quizradar.app.ui.screens.CalendarScreen
import com.quizradar.app.ui.screens.DashboardScreen
import com.quizradar.app.ui.screens.FocusScreen
import com.quizradar.app.ui.screens.GradeCenterScreen
import com.quizradar.app.ui.screens.OnboardingWizardScreen
import com.quizradar.app.ui.screens.SettingsScreen
import com.quizradar.app.ui.screens.TasksScreen
import com.quizradar.app.ui.share.SharedEventDraft
import com.quizradar.app.ui.theme.PillButtonContentPadding
import com.quizradar.app.ui.theme.PillButtonMinHeight
import com.quizradar.app.ui.theme.StatusColors
import com.quizradar.app.ui.theme.filledPill
import com.quizradar.app.ui.theme.quietCardBorder
import com.quizradar.app.ui.theme.quietCardColors
import com.quizradar.app.ui.theme.quietCardElevation
import com.quizradar.app.ui.theme.tonalPill
import kotlinx.coroutines.launch
import java.time.LocalDate

private data class Tab(val label: String, val icon: ImageVector)

private val TABS =
    listOf(
        Tab("Dashboard", Icons.Outlined.SpaceDashboard),
        Tab("Tasks", Icons.Outlined.Checklist),
        Tab("Calendar", Icons.Outlined.CalendarMonth),
        // Grades (Grade Center, A15). `SquareFoot` ships only in the Filled
        // set of the in-tree icon table — the theme agent can swap in a
        // dedicated Outlined grade glyph when one lands in Icons.kt.
        Tab("Grades", Icons.Filled.SquareFoot),
        Tab("Focus", Icons.Outlined.Timer),
    )

@OptIn(ExperimentalMaterial3Api::class)
@Composable
@Suppress("standard:function-naming")
fun AppScaffold(
    viewModel: QuizRadarViewModel,
    onStartGoogleLogin: () -> Unit = {},
    onStartMicrosoftLogin: () -> Unit = {},
    onOpenSettings: () -> Unit = {},
    betaFeedbackAvailable: Boolean = false,
    betaFeedbackShakeEnabled: Boolean = false,
    onBetaFeedbackShakeEnabledChange: (Boolean) -> Unit = {},
    onOpenBetaFeedback: () -> Unit = {},
    betaFeedbackInboxCount: Int = 0,
    betaFeedbackInboxHasErrors: Boolean = false,
    onOpenBetaFeedbackInbox: () -> Unit = {},
    onActiveScreenChanged: (String) -> Unit = {},
) {
    val selectedTab by viewModel.selectedTab.collectAsState()
    val uiState by viewModel.uiState.collectAsState()
    val activeDetailId by viewModel.activeDetailAssessmentId.collectAsState()
    val activeDraft by viewModel.activeCreateEventDraft.collectAsState()
    val toastMessage by viewModel.toastMessage.collectAsState()
    val userName by viewModel.userName.collectAsState()
    val userEmail by viewModel.userEmail.collectAsState()
    val isGoogleConnected by viewModel.googleConnected.collectAsState()
    val isMicrosoftConnected by viewModel.microsoftConnected.collectAsState()
    val isRefreshing by viewModel.isRefreshing.collectAsState()
    val isScanning by viewModel.isScanning.collectAsState()
    val themeMode by viewModel.themeMode.collectAsState(initial = "system")
    val preferredDarkTheme by viewModel.preferredDarkTheme.collectAsState(initial = "obsidian")
    // The AMOLED treatment follows the RESOLVED dark scheme, not a mode
    // string: the pure-black containers over the starfield are active in
    // Dark mode and in System mode with a dark system whenever the preferred
    // dark theme is AMOLED.
    val isAmoledDark =
        preferredDarkTheme == "amoled" &&
            (themeMode == "dark" || (themeMode == "system" && isSystemInDarkTheme()))
    val isReady = uiState is UiState.Ready
    val normalizedTab =
        when {
            selectedTab == "Grade Center" -> "Grades"
            TABS.any { it.label == selectedTab } -> selectedTab
            else -> "Dashboard"
        }
    val context = LocalContext.current
    val snackbarHostState = remember { SnackbarHostState() }
    // The drawer belongs to expanded widths (>= 600dp): the rail header opens
    // it there and the edge-swipe gesture is enabled with it. On compact
    // phones the bottom navigation bar owns every primary destination.
    val drawerState = rememberDrawerState(DrawerValue.Closed)
    val scope = rememberCoroutineScope()
    val statusBarPadding = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    // Material adaptive guidance: bottom navigation on compact widths (< 600dp),
    // a navigation rail on expanded. In multi-window the activity configuration
    // already reflects the window, so no window-size-class artifact is needed.
    val isExpanded = LocalConfiguration.current.screenWidthDp >= 600

    var isSearchOpen by rememberSaveable { mutableStateOf(false) }
    var isAccountOpen by rememberSaveable { mutableStateOf(false) }
    var isHelpOpen by rememberSaveable { mutableStateOf(false) }
    var isAddMenuOpen by rememberSaveable { mutableStateOf(false) }
    var isSettingsOpen by rememberSaveable { mutableStateOf(false) }
    var isNewCourseOpen by rememberSaveable { mutableStateOf(false) }
    var isManualAssessmentOpen by rememberSaveable { mutableStateOf(false) }

    val searchSheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val accountSheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val helpSheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val addMenuSheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val detailSheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val newCourseSheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val manualAssessmentSheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    val backupPickerLauncher =
        rememberLauncherForActivityResult(contract = ActivityResultContracts.GetContent()) { uri ->
            if (uri != null) {
                try {
                    val content =
                        context.contentResolver
                            .openInputStream(uri)
                            ?.bufferedReader()
                            ?.use { it.readText() }
                    if (!content.isNullOrBlank()) {
                        viewModel.importBackup(content)
                    }
                } catch (e: Exception) {
                    viewModel.showToast("Failed to read backup file: ${e.message}")
                }
            }
        }

    // Show FIRST, clear AFTER: clearToast() nulls the keyed state, which
    // restarts this LaunchedEffect and cancels the suspended showSnackbar —
    // the old order made every toast disappear after a single frame.
    LaunchedEffect(toastMessage) {
        val msg = toastMessage ?: return@LaunchedEffect
        snackbarHostState.showSnackbar(msg)
        viewModel.clearToast()
    }

    // Predictive back handler: dismiss layers in strict reverse order before exiting
    BackHandler(
        enabled =
            (isExpanded && drawerState.isOpen) ||
                isSettingsOpen ||
                isNewCourseOpen ||
                isManualAssessmentOpen ||
                isSearchOpen ||
                isAccountOpen ||
                isHelpOpen ||
                isAddMenuOpen ||
                activeDraft != null ||
                activeDetailId != null ||
                (isReady && normalizedTab != "Dashboard"),
    ) {
        when {
            isExpanded && drawerState.isOpen -> scope.launch { drawerState.close() }
            isSettingsOpen -> isSettingsOpen = false
            isNewCourseOpen -> isNewCourseOpen = false
            isManualAssessmentOpen -> isManualAssessmentOpen = false
            isSearchOpen -> isSearchOpen = false
            isAccountOpen -> isAccountOpen = false
            isHelpOpen -> isHelpOpen = false
            isAddMenuOpen -> isAddMenuOpen = false
            activeDraft != null -> viewModel.dismissCreateEventDraft()
            activeDetailId != null -> viewModel.closeAssessmentDetail()
            isReady && normalizedTab != "Dashboard" -> viewModel.selectTab("Dashboard")
        }
    }

    val isOnboardingCompleted by viewModel.onboardingCompleted.collectAsState()

    val currentCourses = (uiState as? UiState.Ready)?.snapshot?.schedule?.courses.orEmpty()
    Stage1OverlayDialogs(
        viewModel = viewModel,
        existingCourses = currentCourses,
    )

    LaunchedEffect(isOnboardingCompleted, isSettingsOpen, normalizedTab) {
        onActiveScreenChanged(
            when {
                !isOnboardingCompleted -> "Onboarding"
                isSettingsOpen -> "Settings"
                else -> normalizedTab
            },
        )
    }

    if (!isOnboardingCompleted) {
        when (val state = uiState) {
            is UiState.Ready -> {
                OnboardingWizardScreen(
                    snapshot = state.snapshot,
                    viewModel = viewModel,
                    onComplete = {
                        viewModel.completeOnboarding()
                    },
                    onStartGoogleLogin = onStartGoogleLogin,
                    onStartMicrosoftLogin = onStartMicrosoftLogin,
                    onImportBackup = {
                        backupPickerLauncher.launch("application/json")
                    },
                    snackbarHostState = snackbarHostState,
                )
                return
            }
            else -> {}
        }
    }

    if (isSettingsOpen) {
        when (val state = uiState) {
            is UiState.Ready -> {
                SettingsScreen(
                    snapshot = state.snapshot,
                    viewModel = viewModel,
                    onNavigateBack = { isSettingsOpen = false },
                    onStartGoogleLogin = onStartGoogleLogin,
                    onStartMicrosoftLogin = onStartMicrosoftLogin,
                    onReRunOnboarding = {
                        isSettingsOpen = false
                        viewModel.reRunOnboarding()
                    },
                    betaFeedbackAvailable = betaFeedbackAvailable,
                    betaFeedbackShakeEnabled = betaFeedbackShakeEnabled,
                    onBetaFeedbackShakeEnabledChange = onBetaFeedbackShakeEnabledChange,
                    onOpenBetaFeedback = onOpenBetaFeedback,
                    betaFeedbackInboxCount = betaFeedbackInboxCount,
                    betaFeedbackInboxHasErrors = betaFeedbackInboxHasErrors,
                    onOpenBetaFeedbackInbox = onOpenBetaFeedbackInbox,
                    snackbarHostState = snackbarHostState,
                )
                return
            }
            else -> {}
        }
    }

    ModalNavigationDrawer(
        drawerState = drawerState,
        gesturesEnabled = isExpanded && isReady,
        drawerContent = {
            ModalDrawerSheet(
                drawerContainerColor = if (isAmoledDark) Color.Black else MaterialTheme.colorScheme.surface,
                // A closed drawer sits off-screen but stays in the semantics
                // tree. Without this, a screen reader walks into invisible
                // menu items (and announces every destination twice), and a
                // test cannot tell the drawer apart from the bottom bar.
                modifier =
                    Modifier.semantics {
                        if (!drawerState.isOpen) invisibleToUser()
                    },
            ) {
                Column(
                    modifier =
                        Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 12.dp)
                            .padding(top = statusBarPadding)
                            .padding(bottom = 24.dp),
                ) {
                    // Brand row
                    Row(
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        QuizRadarLogo(modifier = Modifier.size(28.dp))
                        Spacer(modifier = Modifier.width(12.dp))
                        Text(
                            text = "QuizRadar",
                            style = MaterialTheme.typography.titleMedium,
                        )
                    }
                    HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                    Spacer(modifier = Modifier.height(8.dp))
                    TABS.forEach { tab ->
                        val isSelected = normalizedTab == tab.label
                        NavigationDrawerItem(
                            label = {
                                Text(
                                    text = tab.label,
                                    style = MaterialTheme.typography.bodyMedium,
                                    fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium,
                                )
                            },
                            selected = isSelected,
                            onClick = {
                                viewModel.selectTab(tab.label)
                                scope.launch { drawerState.close() }
                            },
                            icon = { Icon(tab.icon, contentDescription = null) },
                            modifier = Modifier.padding(NavigationDrawerItemDefaults.ItemPadding),
                        )
                    }
                    Spacer(modifier = Modifier.height(8.dp))
                    HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                    Spacer(modifier = Modifier.height(8.dp))
                    NavigationDrawerItem(
                        label = { Text("Account & sources", style = MaterialTheme.typography.bodyMedium) },
                        selected = false,
                        onClick = {
                            scope.launch {
                                drawerState.close()
                                isAccountOpen = true
                            }
                        },
                        icon = { Icon(Icons.Outlined.AccountCircle, contentDescription = null) },
                        modifier = Modifier.padding(NavigationDrawerItemDefaults.ItemPadding),
                    )
                    NavigationDrawerItem(
                        label = { Text("Settings", style = MaterialTheme.typography.bodyMedium) },
                        selected = false,
                        onClick = {
                            scope.launch {
                                drawerState.close()
                                isSettingsOpen = true
                            }
                        },
                        icon = { Icon(Icons.Outlined.Settings, contentDescription = null) },
                        modifier = Modifier.padding(NavigationDrawerItemDefaults.ItemPadding),
                    )
                }
            }
        },
    ) {
        Row(modifier = Modifier.fillMaxSize()) {
            if (isExpanded && isReady) {
                // Expanded window (>= 600dp): primary destinations move from the
                // bottom bar to a navigation rail, and the brand mark heads it.
                NavigationRail(
                    containerColor = if (isAmoledDark) Color.Black else MaterialTheme.colorScheme.surface,
                    modifier =
                        Modifier
                            .padding(top = statusBarPadding)
                            .navigationBarsPadding(),
                ) {
                    Spacer(modifier = Modifier.height(8.dp))
                    IconButton(
                        onClick = { scope.launch { drawerState.open() } },
                        modifier =
                            Modifier
                                .size(48.dp)
                                .semantics { contentDescription = "Open navigation menu" },
                    ) {
                        QuizRadarLogo(modifier = Modifier.size(26.dp))
                    }
                    Spacer(modifier = Modifier.height(8.dp))
                    TABS.forEach { tab ->
                        val isSelected = normalizedTab == tab.label
                        NavigationRailItem(
                            selected = isSelected,
                            onClick = { viewModel.selectTab(tab.label) },
                            icon = { Icon(tab.icon, contentDescription = tab.label) },
                            label = {
                                Text(
                                    text = tab.label,
                                    style = MaterialTheme.typography.labelMedium,
                                    fontWeight =
                                        if (isSelected) {
                                            FontWeight.SemiBold
                                        } else {
                                            FontWeight.Medium
                                        },
                                )
                            },
                            // Distinct tag from the bottom bar so a test can tell
                            // the rail apart from the (hidden) bottom nav.
                            modifier = Modifier.testTag("rail-nav-${tab.label}"),
                            colors =
                                NavigationRailItemDefaults.colors(
                                    selectedIconColor = MaterialTheme.colorScheme.onSecondaryContainer,
                                    selectedTextColor = MaterialTheme.colorScheme.onSecondaryContainer,
                                    indicatorColor = MaterialTheme.colorScheme.secondaryContainer,
                                    unselectedIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                    unselectedTextColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                ),
                        )
                    }
                }
            }
            Scaffold(
                containerColor = if (isAmoledDark) Color.Transparent else MaterialTheme.colorScheme.background,
                contentColor = MaterialTheme.colorScheme.onBackground,
                snackbarHost = { SnackbarHost(hostState = snackbarHostState) },
                topBar = {
                    Column {
                        TopAppBar(
                            colors =
                                TopAppBarDefaults.topAppBarColors(
                                    containerColor =
                                        if (isAmoledDark) {
                                            Color.Black
                                        } else {
                                            MaterialTheme.colorScheme.surface
                                        },
                                    titleContentColor = MaterialTheme.colorScheme.onSurface,
                                ),
                            navigationIcon = {
                                // On expanded widths the mark sits in the rail header,
                                // so the top bar does not show it twice.
                                if (!isExpanded || !isReady) {
                                    // Brand mark heads the top bar on compact phones
                                    // and on Loading/Error states.
                                    Box(
                                        modifier =
                                            Modifier
                                                .size(48.dp)
                                                .semantics { contentDescription = "QuizRadar" },
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        QuizRadarLogo(
                                            modifier = Modifier.size(26.dp),
                                        )
                                    }
                                }
                            },
                            title = {
                                Text(
                                    text = if (isReady) normalizedTab else "QuizRadar",
                                    style = MaterialTheme.typography.titleLarge,
                                    color = MaterialTheme.colorScheme.onSurface,
                                )
                            },
                            actions = {
                                if (isReady) {
                                    // Sync button = the REAL scan (Gmail/Teams/
                                    // Classroom/feeds on this device, via the Rust
                                    // core). It no-ops honestly when no source is
                                    // configured, and shows live progress while the
                                    // core reports its per-source pulses.
                                    IconButton(
                                        onClick = { viewModel.runScan() },
                                        enabled = !isRefreshing && !isScanning,
                                        modifier = Modifier.size(48.dp),
                                    ) {
                                        if (isRefreshing || isScanning) {
                                            // The sync icon gives way to the spinner
                                            // while a scan runs, so the button needs
                                            // its own label to stay speakable.
                                            CircularProgressIndicator(
                                                modifier =
                                                    Modifier
                                                        .size(20.dp)
                                                        .semantics {
                                                            contentDescription = "Scanning announcement sources"
                                                        },
                                                strokeWidth = 2.dp,
                                                color = MaterialTheme.colorScheme.primary,
                                            )
                                        } else {
                                            Icon(
                                                imageVector = Icons.Outlined.Sync,
                                                contentDescription = "Scan announcement sources now",
                                                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                            )
                                        }
                                    }

                                    // Search Button
                                    IconButton(
                                        onClick = { isSearchOpen = true },
                                        modifier = Modifier.size(48.dp),
                                    ) {
                                        Icon(
                                            imageVector = Icons.Outlined.Search,
                                            contentDescription = "Search assessments and topics",
                                            tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                    }

                                    // Settings Button (P3-2): settings used to hide
                                    // behind the profile sheet; now it is one tap
                                    // from every screen. The avatar stays account-only.
                                    IconButton(
                                        onClick = { isSettingsOpen = true },
                                        modifier = Modifier.size(48.dp),
                                    ) {
                                        Icon(
                                            imageVector = Icons.Outlined.Settings,
                                            contentDescription = "Open settings",
                                            tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                    }

                                    // Profile / Avatar Button
                                    val hasAccounts =
                                        isGoogleConnected || isMicrosoftConnected
                                    IconButton(
                                        onClick = { isAccountOpen = true },
                                        modifier =
                                            Modifier
                                                .size(48.dp)
                                                // The green dot is the only sign that an
                                                // account is connected. A screen reader
                                                // must hear it too - state by colour
                                                // alone is invisible to one.
                                                .semantics {
                                                    stateDescription =
                                                        if (hasAccounts) "Connected" else "Not connected"
                                                },
                                    ) {
                                        Box(contentAlignment = Alignment.TopEnd) {
                                            Box(
                                                modifier =
                                                    Modifier
                                                        .size(32.dp)
                                                        .clip(CircleShape)
                                                        .background(MaterialTheme.colorScheme.primaryContainer),
                                                contentAlignment = Alignment.Center,
                                            ) {
                                                Icon(
                                                    imageVector = Icons.Outlined.Person,
                                                    contentDescription = "Account and sources",
                                                    tint = MaterialTheme.colorScheme.onPrimaryContainer,
                                                    modifier = Modifier.size(20.dp),
                                                )
                                            }
                                            if (hasAccounts) {
                                                Box(
                                                    modifier =
                                                        Modifier
                                                            .size(8.dp)
                                                            .clip(CircleShape)
                                                            .background(
                                                                StatusColors.success(
                                                                    MaterialTheme.colorScheme.background.luminance() <
                                                                        0.5f,
                                                                ),
                                                            ),
                                                )
                                            }
                                        }
                                    }
                                }
                            },
                        )
                        HorizontalDivider(
                            thickness = 1.dp,
                            color = MaterialTheme.colorScheme.outlineVariant,
                        )
                    }
                },
                floatingActionButton = {
                    if (isReady && (normalizedTab == "Dashboard" || normalizedTab == "Calendar")) {
                        FloatingActionButton(
                            onClick = { isAddMenuOpen = true },
                            containerColor = MaterialTheme.colorScheme.primary,
                            contentColor = MaterialTheme.colorScheme.onPrimary,
                        ) {
                            Icon(
                                imageVector = Icons.Outlined.Add,
                                contentDescription = "Add event or assessment",
                            )
                        }
                    }
                },
                bottomBar = {
                    if (isReady && !isExpanded) {
                        Column {
                            HorizontalDivider(
                                thickness = 1.dp,
                                color = MaterialTheme.colorScheme.outlineVariant,
                            )
                            NavigationBar(
                                containerColor =
                                    if (isAmoledDark) {
                                        Color.Black
                                    } else {
                                        MaterialTheme.colorScheme.surface
                                    },
                                tonalElevation = 0.dp,
                            ) {
                                TABS.forEach { tab ->
                                    val isSelected = normalizedTab == tab.label
                                    NavigationBarItem(
                                        selected = isSelected,
                                        onClick = { viewModel.selectTab(tab.label) },
                                        icon = { Icon(tab.icon, contentDescription = tab.label) },
                                        // The drawer carries the SAME destination
                                        // labels, so a test that looks the tab up by
                                        // text can no longer tell the bottom bar from
                                        // the (off-screen) drawer sheet. The tag makes
                                        // the two unambiguous.
                                        modifier = Modifier.testTag("bottom-nav-${tab.label}"),
                                        label = {
                                            Text(
                                                text = tab.label,
                                                style = MaterialTheme.typography.labelMedium,
                                                fontWeight =
                                                    if (isSelected) {
                                                        FontWeight.SemiBold
                                                    } else {
                                                        FontWeight.Medium
                                                    },
                                            )
                                        },
                                        colors =
                                            NavigationBarItemDefaults.colors(
                                                selectedIconColor = MaterialTheme.colorScheme.onSecondaryContainer,
                                                selectedTextColor = MaterialTheme.colorScheme.onSecondaryContainer,
                                                indicatorColor = MaterialTheme.colorScheme.secondaryContainer,
                                                unselectedIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                                unselectedTextColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                            ),
                                    )
                                }
                            }
                        }
                    }
                },
            ) { innerPadding ->
                Box(
                    modifier =
                        Modifier
                            .padding(innerPadding)
                            .fillMaxSize(),
                    // On expanded widths the content column is centered and capped
                    // at a readable max width instead of stretching edge to edge.
                    contentAlignment = Alignment.TopCenter,
                ) {
                    Box(
                        modifier =
                            if (isExpanded) {
                                Modifier
                                    .widthIn(max = 840.dp)
                                    .fillMaxWidth()
                                    .padding(horizontal = 20.dp)
                            } else {
                                Modifier.fillMaxSize()
                            },
                    ) {
                        when (val state = uiState) {
                            is UiState.Loading -> {
                                Column(
                                    modifier =
                                        Modifier
                                            .fillMaxSize()
                                            .padding(24.dp),
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.Center,
                                ) {
                                    CircularProgressIndicator(
                                        color = MaterialTheme.colorScheme.primary,
                                        modifier =
                                            Modifier.semantics {
                                                contentDescription = "Loading your exam radar"
                                            },
                                    )
                                    Spacer(modifier = Modifier.height(16.dp))
                                    Text(
                                        text = "Loading your exam radar…",
                                        style = MaterialTheme.typography.bodyMedium,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                            }

                            is UiState.Error -> {
                                // The bare error text used to dead-end: no way
                                // forward but killing the app. Wrap raw SQLite /
                                // core exceptions in a plain-English heading while
                                // keeping the technical detail cleanly labeled
                                // alongside real recovery actions.
                                val errorHeadline =
                                    if (state.message.contains("sqlite", ignoreCase = true) ||
                                        state.message.contains("database", ignoreCase = true) ||
                                        state.message.contains("disk image", ignoreCase = true)
                                    ) {
                                        "Unable to open local database"
                                    } else {
                                        "Something went wrong loading your schedule"
                                    }
                                Box(
                                    modifier =
                                        Modifier
                                            .fillMaxSize()
                                            .padding(20.dp),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Card(
                                        shape = MaterialTheme.shapes.medium,
                                        colors = CardDefaults.quietCardColors(),
                                        border = CardDefaults.quietCardBorder(),
                                        elevation = CardDefaults.quietCardElevation(),
                                        modifier =
                                            Modifier
                                                .widthIn(max = 420.dp)
                                                .fillMaxWidth(),
                                    ) {
                                        Column(modifier = Modifier.padding(20.dp)) {
                                            Row(verticalAlignment = Alignment.CenterVertically) {
                                                Icon(
                                                    imageVector = Icons.Outlined.Warning,
                                                    contentDescription = null,
                                                    tint = MaterialTheme.colorScheme.error,
                                                    modifier = Modifier.size(20.dp),
                                                )
                                                Spacer(modifier = Modifier.width(8.dp))
                                                Text(
                                                    text = errorHeadline,
                                                    style = MaterialTheme.typography.titleMedium,
                                                    color = MaterialTheme.colorScheme.onSurface,
                                                )
                                            }
                                            Spacer(modifier = Modifier.height(8.dp))
                                            Text(
                                                text =
                                                    "Your timetable and exams could not be loaded right now. " +
                                                        "Try reloading or restoring a backup file.",
                                                style = MaterialTheme.typography.bodyMedium,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            )
                                            Spacer(modifier = Modifier.height(12.dp))
                                            Text(
                                                text = "Technical details: ${state.message}",
                                                style = MaterialTheme.typography.bodySmall,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            )
                                            Spacer(modifier = Modifier.height(20.dp))
                                            Button(
                                                onClick = { viewModel.loadState() },
                                                colors = ButtonDefaults.filledPill(),
                                                contentPadding = PillButtonContentPadding,
                                                modifier =
                                                    Modifier
                                                        .fillMaxWidth()
                                                        .defaultMinSize(minHeight = PillButtonMinHeight),
                                            ) {
                                                Text(
                                                    text = "Retry",
                                                    style = MaterialTheme.typography.labelLarge,
                                                )
                                            }
                                            Spacer(modifier = Modifier.height(8.dp))
                                            FilledTonalButton(
                                                onClick = { backupPickerLauncher.launch("application/json") },
                                                colors = ButtonDefaults.tonalPill(),
                                                contentPadding = PillButtonContentPadding,
                                                modifier =
                                                    Modifier
                                                        .fillMaxWidth()
                                                        .defaultMinSize(minHeight = PillButtonMinHeight),
                                            ) {
                                                Text(
                                                    text = "Restore from backup",
                                                    style = MaterialTheme.typography.labelLarge,
                                                )
                                            }
                                        }
                                    }
                                }
                            }

                            is UiState.Ready -> {
                                val renderDashboard: @Composable () -> Unit = {
                                    DashboardScreen(
                                        snapshot = state.snapshot,
                                        viewModel = viewModel,
                                        onViewCalendar = { viewModel.selectTab("Calendar") },
                                        onOpenAccount = { isAccountOpen = true },
                                        onAddCourse = { isNewCourseOpen = true },
                                        onImportBackup = { backupPickerLauncher.launch("application/json") },
                                        onAddEvent = { isAddMenuOpen = true },
                                        onOpenSettings = { isSettingsOpen = true },
                                    )
                                }
                                AnimatedContent(
                                    targetState = selectedTab,
                                    transitionSpec = {
                                        fadeIn(animationSpec = tween(180)) togetherWith
                                            fadeOut(animationSpec = tween(150))
                                    },
                                    label = "tab_crossfade",
                                ) { currentTab ->
                                    when (currentTab) {
                                        "Dashboard" -> renderDashboard()

                                        "Tasks" ->
                                            TasksScreen(
                                                snapshot = state.snapshot,
                                                viewModel = viewModel,
                                                onOpenGradeCenter = { viewModel.selectTab("Grades") },
                                            )

                                        "Calendar" ->
                                            CalendarScreen(
                                                snapshot = state.snapshot,
                                                viewModel = viewModel,
                                            )

                                        "Grades", "Grade Center" ->
                                            GradeCenterScreen(
                                                snapshot = state.snapshot,
                                                viewModel = viewModel,
                                            )

                                        "Focus" ->
                                            FocusScreen(
                                                snapshot = state.snapshot,
                                                viewModel = viewModel,
                                            )

                                        else -> renderDashboard()
                                    }
                                }

                                // Search Sheet
                                if (isSearchOpen) {
                                    SearchSheet(
                                        snapshot = state.snapshot,
                                        sheetState = searchSheetState,
                                        onDismiss = { isSearchOpen = false },
                                        onSelectAssessment = { id ->
                                            viewModel.openAssessmentDetail(id)
                                        },
                                    )
                                }

                                // Account & Connections Sheet
                                if (isAccountOpen) {
                                    AccountSheet(
                                        isGoogleConnected = isGoogleConnected,
                                        isMicrosoftConnected = isMicrosoftConnected,
                                        sheetState = accountSheetState,
                                        onDismiss = { isAccountOpen = false },
                                        onStartGoogleLogin = onStartGoogleLogin,
                                        onDisconnectGoogle = { viewModel.disconnectGoogle() },
                                        onStartMicrosoftLogin = onStartMicrosoftLogin,
                                        onDisconnectMicrosoft = { viewModel.disconnectMicrosoft() },
                                        onOpenSettings = {
                                            isAccountOpen = false
                                            isSettingsOpen = true
                                            onOpenSettings()
                                        },
                                        onOpenHelp = {
                                            isAccountOpen = false
                                            isHelpOpen = true
                                        },
                                        userName = userName,
                                        userEmail = userEmail,
                                    )
                                }

                                // Help & FAQ Sheet
                                if (isHelpOpen) {
                                    HelpSheet(
                                        sheetState = helpSheetState,
                                        onDismiss = { isHelpOpen = false },
                                    )
                                }

                                // Add Menu Sheet (triggered by Floating Action Button)
                                if (isAddMenuOpen) {
                                    AddActionMenuSheet(
                                        sheetState = addMenuSheetState,
                                        onDismiss = { isAddMenuOpen = false },
                                        onNewAssessment = { isManualAssessmentOpen = true },
                                        onNewCustomEvent = {
                                            viewModel.openCreateEventDraft(
                                                SharedEventDraft(
                                                    title = "",
                                                    courseId = null,
                                                    dateIso = LocalDate.now(),
                                                    notes = "",
                                                ),
                                            )
                                        },
                                        onNewCourse = {
                                            isNewCourseOpen = true
                                        },
                                        onImportBackup = { backupPickerLauncher.launch("application/json") },
                                    )
                                }

                                // Manual Assessment Sheet (from Add Menu, A08).
                                // The sheet owns the draft and closes ONLY on a
                                // confirmed core save — the onResult callback
                                // decides, never an optimistic dismissal.
                                if (isManualAssessmentOpen) {
                                    ManualAssessmentSheet(
                                        courses = state.snapshot.schedule.courses,
                                        sheetState = manualAssessmentSheetState,
                                        onDismiss = { isManualAssessmentOpen = false },
                                        onSave = { assessmentJson, onResult ->
                                            viewModel.upsertAssessment(assessmentJson, onResult)
                                        },
                                    )
                                }

                                // New Course Sheet (from Add Menu)
                                if (isNewCourseOpen) {
                                    val coreUnlinkedCodes by viewModel.unlinkedCourseCodes.collectAsState()
                                    val (unlinkedCourseCodes, unlinkedCodeCounts) =
                                        remember(
                                            state.snapshot.schedule.courses,
                                            state.snapshot.assessments,
                                            coreUnlinkedCodes,
                                        ) {
                                            buildUnlinkedCourseCodeOptions(state.snapshot, coreUnlinkedCodes)
                                        }
                                    CourseEditorSheet(
                                        course = null,
                                        initialSlots = emptyList(),
                                        sheetState = newCourseSheetState,
                                        onDismiss = { isNewCourseOpen = false },
                                        onSave = { newCourse, slots ->
                                            viewModel.upsertCourse(newCourse, slots)
                                            isNewCourseOpen = false
                                        },
                                        unlinkedCourseCodes = unlinkedCourseCodes,
                                        unlinkedCodeCounts = unlinkedCodeCounts,
                                    )
                                }

                                // Active Assessment Detail Sheet
                                val selectedAssessment =
                                    activeDetailId?.let { id ->
                                        state.snapshot.assessments.find { it.id == id }
                                    }

                                if (selectedAssessment != null) {
                                    AssessmentDetailSheet(
                                        assessment = selectedAssessment,
                                        allAssessments = state.snapshot.assessments,
                                        completedTopicsMap = state.snapshot.completedTopics,
                                        sheetState = detailSheetState,
                                        onDismiss = { viewModel.closeAssessmentDetail() },
                                        onToggleTopic = { key, done -> viewModel.toggleTopic(key, done) },
                                        onSaveGrade = { achieved, max, weight ->
                                            viewModel.saveGrade(selectedAssessment.id, achieved, max, weight)
                                        },
                                        onExportIcs = {
                                            viewModel.exportIcs(selectedAssessment.id)
                                        },
                                        onOpenPractice = {
                                            viewModel.closeAssessmentDetail()
                                            viewModel.openPracticeQuiz(selectedAssessment.id)
                                            viewModel.selectTab("Focus")
                                        },
                                        onOpenPomodoro = { topicTitle ->
                                            viewModel.closeAssessmentDetail()
                                            viewModel.openPomodoro(selectedAssessment.id, topicTitle)
                                            viewModel.selectTab("Focus")
                                        },
                                        courseColorsById =
                                            state.snapshot.schedule.courses.associate { it.id to it.color },
                                        courses = state.snapshot.schedule.courses,
                                        onReassignCourse = { newCourseId, addAlias ->
                                            viewModel.reassignAssessmentCourse(
                                                selectedAssessment.id,
                                                newCourseId,
                                                addAlias,
                                            )
                                        },
                                    )
                                }

                                // Create/Edit Event Sheet (from draft). The
                                // sheet closes only when the save REALLY
                                // succeeded: addCustomEvent clears the draft on
                                // success (which removes the sheet) and keeps
                                // it open on failure with a toast saying why -
                                // the user's text is never thrown away.
                                if (activeDraft != null) {
                                    CreateEventSheet(
                                        draft = activeDraft,
                                        onSave = { event ->
                                            viewModel.addCustomEvent(event)
                                        },
                                        onDismiss = { viewModel.dismissCreateEventDraft() },
                                        courses = state.snapshot.schedule.courses,
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun Stage1OverlayDialogs(
    viewModel: QuizRadarViewModel,
    existingCourses: List<com.quizradar.app.model.CourseModel>,
) {
    val syllabusImportState by viewModel.syllabusImportState.collectAsState()
    val coursePackShareState by viewModel.coursePackShareState.collectAsState()
    val coursePackImportState by viewModel.coursePackImportState.collectAsState()

    when (val state = syllabusImportState) {
        is SyllabusImportState.Working -> SyllabusImportWorkingDialog(fileCount = state.fileCount)
        is SyllabusImportState.Preview ->
            SyllabusImportPreviewDialog(
                extracted = state.extracted,
                fileErrors = state.fileErrors,
                onApply = { semester, courses, slots, assessments ->
                    viewModel.applyImportedSyllabi(semester, courses, slots, assessments)
                },
                onDismiss = { viewModel.dismissSyllabusImport() },
            )
        is SyllabusImportState.Applied ->
            SyllabusImportAppliedDialog(
                report = state.report,
                courseIds = state.courseIds,
                onShareCourse = { cid ->
                    viewModel.dismissSyllabusImport()
                    viewModel.openShareCoursePack(cid)
                },
                onDismiss = { viewModel.dismissSyllabusImport() },
            )
        is SyllabusImportState.Failed ->
            SyllabusImportErrorDialog(
                message = state.message,
                onDismiss = { viewModel.dismissSyllabusImport() },
            )
        is SyllabusImportState.Idle -> {}
    }

    when (val state = coursePackShareState) {
        is CoursePackShareState.Loading ->
            CoursePackShareDialog(
                export = null,
                isLoading = true,
                errorMessage = null,
                onCopied = { msg -> viewModel.showToast(msg) },
                onDismiss = { viewModel.dismissCoursePackDialogs() },
            )
        is CoursePackShareState.Ready ->
            CoursePackShareDialog(
                export = state.export,
                isLoading = false,
                errorMessage = null,
                onCopied = { msg -> viewModel.showToast(msg) },
                onDismiss = { viewModel.dismissCoursePackDialogs() },
            )
        is CoursePackShareState.Failed ->
            CoursePackShareDialog(
                export = null,
                isLoading = false,
                errorMessage = state.message,
                onCopied = { msg -> viewModel.showToast(msg) },
                onDismiss = { viewModel.dismissCoursePackDialogs() },
            )
        is CoursePackShareState.Idle -> {}
    }

    when (val state = coursePackImportState) {
        is CoursePackImportState.PasteInput ->
            CoursePackImportDialog(
                rawInput = state.initialText,
                pack = null,
                existingCourses = existingCourses,
                isBusy = false,
                errorMessage = state.error,
                onPreviewLink = { text -> viewModel.previewCoursePackLink(text) },
                onApplyImport = {},
                onDismiss = { viewModel.dismissCoursePackDialogs() },
            )
        is CoursePackImportState.Decoding, is CoursePackImportState.Importing ->
            CoursePackImportDialog(
                rawInput = null,
                pack = null,
                existingCourses = existingCourses,
                isBusy = true,
                errorMessage = null,
                onPreviewLink = {},
                onApplyImport = {},
                onDismiss = { viewModel.dismissCoursePackDialogs() },
            )
        is CoursePackImportState.Preview ->
            CoursePackImportDialog(
                rawInput = state.rawInput,
                pack = state.pack,
                existingCourses = existingCourses,
                isBusy = false,
                errorMessage = null,
                onPreviewLink = { text -> viewModel.previewCoursePackLink(text) },
                onApplyImport = { text -> viewModel.applyCoursePackImport(text) },
                onDismiss = { viewModel.dismissCoursePackDialogs() },
            )
        is CoursePackImportState.Failed ->
            CoursePackImportDialog(
                rawInput = state.rawInput,
                pack = null,
                existingCourses = existingCourses,
                isBusy = false,
                errorMessage = state.message,
                onPreviewLink = { text -> viewModel.previewCoursePackLink(text) },
                onApplyImport = {},
                onDismiss = { viewModel.dismissCoursePackDialogs() },
            )
        is CoursePackImportState.Idle -> {}
    }
}
