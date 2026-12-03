package com.quizradar.app.ui.detail

import android.nfc.NfcAdapter
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.SheetState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.quizradar.app.core.DiscoveredLanPeer
import com.quizradar.app.core.LanNsdManager
import com.quizradar.app.core.NfcSyncUiState
import com.quizradar.app.core.QrCodeEncoder
import com.quizradar.app.ui.LanHostUiState
import com.quizradar.app.ui.QuizRadarViewModel
import com.quizradar.app.ui.icons.Icons
import com.quizradar.app.ui.theme.PillButtonContentPadding
import com.quizradar.app.ui.theme.PillButtonMinHeight
import com.quizradar.app.ui.theme.filledPill
import com.quizradar.app.ui.theme.quietCardBorder
import com.quizradar.app.ui.theme.quietCardColors
import com.quizradar.app.ui.theme.quietCardElevation
import com.quizradar.app.ui.theme.quietTextFieldColors
import com.quizradar.app.ui.theme.tonalPill
import kotlin.math.floor

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LocalSyncSheet(
    viewModel: QuizRadarViewModel,
    sheetState: SheetState,
    onDismiss: () -> Unit,
    onShareSyncFile: () -> Unit,
    onOpenMergeLinkDialog: () -> Unit,
    onCopySyncLink: () -> Unit,
    onShowCompactQr: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val nfcAdapter = remember(context) { NfcAdapter.getDefaultAdapter(context) }
    val hasNfcHardware = nfcAdapter != null
    val isNfcEnabled = nfcAdapter?.isEnabled == true

    val nfcState by viewModel.nfcSyncState.collectAsState()
    val lanHostState by viewModel.lanHostState.collectAsState()
    var discoveredPeers by remember { mutableStateOf<List<DiscoveredLanPeer>>(emptyList()) }
    var pinPeer by remember { mutableStateOf<DiscoveredLanPeer?>(null) }
    var pinInput by rememberSaveable { mutableStateOf("") }
    var pinError by remember { mutableStateOf<String?>(null) }
    var isPinSyncing by remember { mutableStateOf(false) }
    var showExpandedLanQr by remember { mutableStateOf(false) }

    val activeLanSession = (lanHostState as? LanHostUiState.Active)?.session

    // Ephemeral mDNS/NSD advertisement (non-secret public fp + name only)
    DisposableEffect(
        context,
        activeLanSession?.port,
        activeLanSession?.fingerprintB64Url,
    ) {
        val regHandle =
            if (activeLanSession != null) {
                LanNsdManager.registerHost(
                    context = context,
                    port = activeLanSession.port,
                    fingerprintB64Url = activeLanSession.fingerprintB64Url,
                )
            } else {
                null
            }
        onDispose { regHandle?.close() }
    }

    // Ephemeral mDNS/NSD discovery while the sheet is open
    DisposableEffect(context, activeLanSession?.fingerprintB64Url) {
        val discHandle =
            LanNsdManager.startDiscovery(
                context = context,
                excludeFingerprint = activeLanSession?.fingerprintB64Url,
            ) { peers ->
                discoveredPeers = peers
            }
        onDispose { discHandle.close() }
    }

    // Never leave HCE hosting, Reader Mode, or LAN HTTPS open after sheet dismissal.
    DisposableEffect(Unit) {
        onDispose {
            viewModel.stopNfcSync()
            viewModel.stopLanHostSession()
        }
    }

    val statusBarPadding = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val compactRowPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp)

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = MaterialTheme.colorScheme.surface,
        modifier = modifier.padding(top = statusBarPadding),
    ) {
        Column(
            modifier =
                Modifier
                    .fillMaxWidth()
                    .verticalScroll(rememberScrollState())
                    .imePadding()
                    .navigationBarsPadding()
                    .padding(horizontal = 20.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = "Local Peer Sync Hub",
                        style = MaterialTheme.typography.titleLarge,
                        fontWeight = FontWeight.Bold,
                    )
                    Text(
                        text = "Two-way data-only sync across phones & Desktop — zero cloud relays",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                IconButton(onClick = onDismiss) {
                    Icon(Icons.Outlined.Close, contentDescription = "Close Local Sync Hub")
                }
            }

            // 1. NFC Tap-to-Sync (Phone <-> Phone, Offline)
            Card(
                shape = MaterialTheme.shapes.medium,
                colors = CardDefaults.quietCardColors(),
                border = CardDefaults.quietCardBorder(),
                elevation = CardDefaults.quietCardElevation(),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Text(
                        text = "NFC Tap-to-Sync (Offline Phone ↔ Phone)",
                        style = MaterialTheme.typography.titleMedium,
                    )
                    Spacer(modifier = Modifier.height(4.dp))
                    Text(
                        text =
                            "Works in airplane mode or isolated campus Wi-Fi. One phone taps Send & Sync " +
                                "(HCE), the other taps Receive & Sync, then hold backs together for 1–3s.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(modifier = Modifier.height(10.dp))

                    if (!hasNfcHardware) {
                        Text(
                            text = "This device does not have NFC hardware — use Wi-Fi Sync or Quick Share below.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    } else if (!isNfcEnabled) {
                        Text(
                            text = "NFC is turned off in Android system settings. Turn NFC on to use Tap-to-Sync.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.error,
                        )
                    } else {
                        when (val s = nfcState) {
                            is NfcSyncUiState.Idle -> {
                                Row(
                                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Button(
                                        onClick = { viewModel.startNfcHosting() },
                                        colors = ButtonDefaults.filledPill(),
                                        contentPadding = compactRowPadding,
                                        modifier =
                                            Modifier
                                                .weight(1f)
                                                .defaultMinSize(minHeight = PillButtonMinHeight),
                                    ) {
                                        Text("Send & Sync", style = MaterialTheme.typography.labelMedium)
                                    }
                                    Button(
                                        onClick = { viewModel.startNfcReceiving() },
                                        colors = ButtonDefaults.tonalPill(),
                                        contentPadding = compactRowPadding,
                                        modifier =
                                            Modifier
                                                .weight(1f)
                                                .defaultMinSize(minHeight = PillButtonMinHeight),
                                    ) {
                                        Text("Receive & Sync", style = MaterialTheme.typography.labelMedium)
                                    }
                                }
                            }
                            is NfcSyncUiState.Hosting -> {
                                Surface(
                                    shape = RoundedCornerShape(12.dp),
                                    color = MaterialTheme.colorScheme.surfaceVariant,
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Column(modifier = Modifier.padding(12.dp)) {
                                        Text(
                                            text = "Hosting Tap-to-Sync (${(s.payloadBytes + 1023) / 1024} KB compressed)",
                                            style = MaterialTheme.typography.titleSmall,
                                            fontWeight = FontWeight.SemiBold,
                                        )
                                        Spacer(modifier = Modifier.height(4.dp))
                                        Text(
                                            text = s.statusText,
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                        Spacer(modifier = Modifier.height(8.dp))
                                        OutlinedButton(
                                            onClick = { viewModel.stopNfcSync() },
                                            modifier = Modifier.defaultMinSize(minHeight = PillButtonMinHeight),
                                        ) {
                                            Text("Stop NFC Host")
                                        }
                                    }
                                }
                            }
                            is NfcSyncUiState.Receiving -> {
                                Surface(
                                    shape = RoundedCornerShape(12.dp),
                                    color = MaterialTheme.colorScheme.surfaceVariant,
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Column(modifier = Modifier.padding(12.dp)) {
                                        Text(
                                            text = "Ready to Scan Peer Phone",
                                            style = MaterialTheme.typography.titleSmall,
                                            fontWeight = FontWeight.SemiBold,
                                        )
                                        Spacer(modifier = Modifier.height(4.dp))
                                        Text(
                                            text = s.statusText,
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                        Spacer(modifier = Modifier.height(8.dp))
                                        OutlinedButton(
                                            onClick = { viewModel.stopNfcSync() },
                                            modifier = Modifier.defaultMinSize(minHeight = PillButtonMinHeight),
                                        ) {
                                            Text("Cancel Scan")
                                        }
                                    }
                                }
                            }
                            is NfcSyncUiState.Transferring -> {
                                val fraction =
                                    if (s.totalSteps > 0) {
                                        (s.completedSteps.toFloat() / s.totalSteps.toFloat()).coerceIn(0f, 1f)
                                    } else {
                                        0f
                                    }
                                Column(modifier = Modifier.fillMaxWidth()) {
                                    Text(
                                        text = "${s.phase} (${s.completedSteps}/${s.totalSteps})",
                                        style = MaterialTheme.typography.labelLarge,
                                    )
                                    Spacer(modifier = Modifier.height(8.dp))
                                    LinearProgressIndicator(
                                        progress = { fraction },
                                        modifier = Modifier.fillMaxWidth(),
                                    )
                                    Spacer(modifier = Modifier.height(8.dp))
                                    OutlinedButton(
                                        onClick = { viewModel.stopNfcSync() },
                                        modifier = Modifier.defaultMinSize(minHeight = PillButtonMinHeight),
                                    ) {
                                        Text("Cancel NFC Sync")
                                    }
                                }
                            }
                            is NfcSyncUiState.Completed -> {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Icon(
                                        Icons.Outlined.CheckCircle,
                                        contentDescription = null,
                                        tint = MaterialTheme.colorScheme.primary,
                                        modifier = Modifier.size(18.dp),
                                    )
                                    Spacer(modifier = Modifier.width(8.dp))
                                    Text(
                                        text = s.summary,
                                        style = MaterialTheme.typography.bodySmall,
                                        modifier = Modifier.weight(1f),
                                    )
                                }
                                Spacer(modifier = Modifier.height(8.dp))
                                TextButton(onClick = { viewModel.stopNfcSync() }) {
                                    Text("Done")
                                }
                            }
                            is NfcSyncUiState.Error -> {
                                Text(
                                    text = s.message,
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.error,
                                )
                                Spacer(modifier = Modifier.height(8.dp))
                                TextButton(onClick = { viewModel.stopNfcSync() }) {
                                    Text("Try Again")
                                }
                            }
                        }
                    }
                }
            }

            // 2. Wi-Fi Sync Host & Nearby Discovery (Pinned HTTPS + mDNS/NSD)
            Card(
                shape = MaterialTheme.shapes.medium,
                colors = CardDefaults.quietCardColors(),
                border = CardDefaults.quietCardBorder(),
                elevation = CardDefaults.quietCardElevation(),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Text(
                        text = "Wi-Fi Sync (Phone ↔ Phone & Desktop)",
                        style = MaterialTheme.typography.titleMedium,
                    )
                    Spacer(modifier = Modifier.height(4.dp))
                    Text(
                        text =
                            "Encrypted two-way transfer with no size cap. Host shows a one-time QR and " +
                                "6-digit PIN; auto-closes after 1 sync or 5 minutes.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(modifier = Modifier.height(10.dp))

                    when (val hostState = lanHostState) {
                        is LanHostUiState.Idle -> {
                            Button(
                                onClick = { viewModel.startLanHostSession() },
                                colors = ButtonDefaults.tonalPill(),
                                contentPadding = PillButtonContentPadding,
                                modifier = Modifier.fillMaxWidth().defaultMinSize(minHeight = PillButtonMinHeight),
                            ) {
                                Icon(Icons.Outlined.Sync, contentDescription = null, modifier = Modifier.size(16.dp))
                                Spacer(modifier = Modifier.width(8.dp))
                                Text("Start Wi-Fi Sync Host", style = MaterialTheme.typography.labelLarge)
                            }
                        }
                        is LanHostUiState.Starting -> {
                            Text(
                                text = "Starting encrypted Wi-Fi Sync session…",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        is LanHostUiState.Active -> {
                            Surface(
                                shape = RoundedCornerShape(12.dp),
                                color = MaterialTheme.colorScheme.surfaceVariant,
                                modifier = Modifier.fillMaxWidth(),
                            ) {
                                Column(
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    modifier = Modifier.fillMaxWidth().padding(14.dp),
                                ) {
                                    Row(
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                        verticalAlignment = Alignment.CenterVertically,
                                        modifier = Modifier.fillMaxWidth(),
                                    ) {
                                        Text(
                                            text = "https://${hostState.session.host}:${hostState.session.port}",
                                            style = MaterialTheme.typography.labelMedium,
                                            fontFamily = FontFamily.Monospace,
                                        )
                                        Text(
                                            text = formatSecondsCountdown(hostState.secondsLeft),
                                            style =
                                                MaterialTheme.typography.labelMedium.copy(
                                                    fontFeatureSettings = "tnum",
                                                    fontWeight = FontWeight.Bold,
                                                ),
                                            color = MaterialTheme.colorScheme.primary,
                                        )
                                    }
                                    Spacer(modifier = Modifier.height(10.dp))
                                    LanQrCanvas(
                                        matrix = hostState.session.qrMatrix,
                                        sizeDp = 188,
                                        onClick = { showExpandedLanQr = true },
                                    )
                                    Spacer(modifier = Modifier.height(10.dp))
                                    val pinFormatted =
                                        "${hostState.session.pin.take(3)} ${hostState.session.pin.drop(3)}"
                                    Text(
                                        text = "Nearby PIN: $pinFormatted",
                                        style =
                                            MaterialTheme.typography.titleMedium.copy(
                                                fontFamily = FontFamily.Monospace,
                                                fontWeight = FontWeight.Bold,
                                                fontFeatureSettings = "tnum",
                                            ),
                                    )
                                    Text(
                                        text = "Tap QR to enlarge or scan/paste on another phone or Desktop.",
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                    Spacer(modifier = Modifier.height(10.dp))
                                    OutlinedButton(
                                        onClick = { viewModel.stopLanHostSession() },
                                        modifier = Modifier.defaultMinSize(minHeight = PillButtonMinHeight),
                                    ) {
                                        Text("Stop Wi-Fi Host")
                                    }
                                }
                            }
                        }
                        is LanHostUiState.Completed -> {
                            Text(
                                text = hostState.summary,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.primary,
                            )
                            Spacer(modifier = Modifier.height(6.dp))
                            TextButton(onClick = { viewModel.stopLanHostSession() }) {
                                Text("Done")
                            }
                        }
                        is LanHostUiState.Error -> {
                            Text(
                                text = hostState.message,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.error,
                            )
                            Spacer(modifier = Modifier.height(6.dp))
                            TextButton(onClick = { viewModel.startLanHostSession() }) {
                                Text("Restart Host")
                            }
                        }
                    }

                    Spacer(modifier = Modifier.height(12.dp))
                    Text(
                        text = "Nearby on Wi-Fi (${discoveredPeers.size})",
                        style = MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.SemiBold,
                    )
                    Spacer(modifier = Modifier.height(6.dp))
                    if (discoveredPeers.isEmpty()) {
                        Text(
                            text =
                                "Scanning this Wi-Fi/hotspot for QuizRadar peers… If campus Wi-Fi isolates " +
                                    "devices, use NFC Tap-to-Sync above or a phone hotspot.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    } else {
                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            discoveredPeers.forEach { peer ->
                                Surface(
                                    onClick = {
                                        pinPeer = peer
                                        pinInput = ""
                                        pinError = null
                                    },
                                    shape = RoundedCornerShape(12.dp),
                                    color = MaterialTheme.colorScheme.surfaceVariant,
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        modifier = Modifier.padding(horizontal = 14.dp, vertical = 12.dp),
                                    ) {
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(
                                                text = peer.displayName,
                                                style = MaterialTheme.typography.bodyMedium,
                                                fontWeight = FontWeight.SemiBold,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                            Text(
                                                text = "${peer.host}:${peer.port}",
                                                style = MaterialTheme.typography.bodySmall,
                                                fontFamily = FontFamily.Monospace,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            )
                                        }
                                        Text(
                                            text = "Enter PIN",
                                            style = MaterialTheme.typography.labelMedium,
                                            color = MaterialTheme.colorScheme.primary,
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // 3. Quick Share / Sync File
            Card(
                shape = MaterialTheme.shapes.medium,
                colors = CardDefaults.quietCardColors(),
                border = CardDefaults.quietCardBorder(),
                elevation = CardDefaults.quietCardElevation(),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Text(
                        text = "Quick Share / Sync File",
                        style = MaterialTheme.typography.titleMedium,
                    )
                    Spacer(modifier = Modifier.height(4.dp))
                    Text(
                        text =
                            "Send a data-only .json sync file over Quick Share or Nearby Share. Files " +
                                "shared to QuizRadar merge additively without overwriting existing work.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(modifier = Modifier.height(10.dp))
                    Button(
                        onClick = onShareSyncFile,
                        colors = ButtonDefaults.tonalPill(),
                        contentPadding = PillButtonContentPadding,
                        modifier = Modifier.fillMaxWidth().defaultMinSize(minHeight = PillButtonMinHeight),
                    ) {
                        Icon(Icons.Outlined.UploadFile, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(modifier = Modifier.width(8.dp))
                        Text("Share Sync File", style = MaterialTheme.typography.labelLarge)
                    }
                }
            }

            // 4. Offline Sync Link & Compact QR Fallback
            Card(
                shape = MaterialTheme.shapes.medium,
                colors = CardDefaults.quietCardColors(),
                border = CardDefaults.quietCardBorder(),
                elevation = CardDefaults.quietCardElevation(),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Text(
                        text = "Offline Sync Link & Compact QR",
                        style = MaterialTheme.typography.titleMedium,
                    )
                    Spacer(modifier = Modifier.height(10.dp))
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Button(
                            onClick = onCopySyncLink,
                            colors = ButtonDefaults.tonalPill(),
                            contentPadding = compactRowPadding,
                            modifier = Modifier.weight(1f).defaultMinSize(minHeight = PillButtonMinHeight),
                        ) {
                            Text("Copy Link", style = MaterialTheme.typography.labelMedium)
                        }
                        Button(
                            onClick = {
                                onDismiss()
                                onOpenMergeLinkDialog()
                            },
                            colors = ButtonDefaults.tonalPill(),
                            contentPadding = compactRowPadding,
                            modifier = Modifier.weight(1f).defaultMinSize(minHeight = PillButtonMinHeight),
                        ) {
                            Text("Paste Link", style = MaterialTheme.typography.labelMedium)
                        }
                        Button(
                            onClick = {
                                onDismiss()
                                onShowCompactQr()
                            },
                            colors = ButtonDefaults.tonalPill(),
                            contentPadding = compactRowPadding,
                            modifier = Modifier.weight(1f).defaultMinSize(minHeight = PillButtonMinHeight),
                        ) {
                            Text("Show QR", style = MaterialTheme.typography.labelMedium)
                        }
                    }
                }
            }

            Spacer(modifier = Modifier.height(12.dp))
        }
    }

    val targetPeer = pinPeer
    if (targetPeer != null) {
        AlertDialog(
            onDismissRequest = { if (!isPinSyncing) pinPeer = null },
            title = { Text("Sync with ${targetPeer.displayName}") },
            text = {
                Column {
                    Text(
                        text = "Enter the 6-digit Nearby PIN shown on ${targetPeer.displayName}.",
                        style = MaterialTheme.typography.bodySmall,
                    )
                    Spacer(modifier = Modifier.height(10.dp))
                    OutlinedTextField(
                        value = pinInput,
                        onValueChange = { raw ->
                            pinInput = raw.filter { it.isDigit() }.take(6)
                            pinError = null
                        },
                        label = { Text("6-digit PIN") },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                        colors = OutlinedTextFieldDefaults.quietTextFieldColors(),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    if (pinError != null) {
                        Spacer(modifier = Modifier.height(6.dp))
                        Text(
                            text = pinError.orEmpty(),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.error,
                        )
                    }
                }
            },
            confirmButton = {
                TextButton(
                    enabled = !isPinSyncing && pinInput.length == 6,
                    onClick = {
                        isPinSyncing = true
                        pinError = null
                        viewModel.syncWithDiscoveredLanPeer(targetPeer, pinInput) { result ->
                            isPinSyncing = false
                            if (result.isSuccess) {
                                pinPeer = null
                            } else {
                                pinError = result.exceptionOrNull()?.message ?: "PIN rejected."
                            }
                        }
                    },
                ) {
                    Text(if (isPinSyncing) "Syncing…" else "Connect & Sync")
                }
            },
            dismissButton = {
                TextButton(
                    enabled = !isPinSyncing,
                    onClick = { pinPeer = null },
                ) {
                    Text("Cancel")
                }
            },
        )
    }

    if (showExpandedLanQr && activeLanSession != null) {
        AlertDialog(
            onDismissRequest = { showExpandedLanQr = false },
            title = { Text("Enlarged Wi-Fi Sync QR") },
            text = {
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    LanQrCanvas(matrix = activeLanSession.qrMatrix, sizeDp = 280, onClick = {})
                    Spacer(modifier = Modifier.height(10.dp))
                    Text(
                        text = "PIN: ${activeLanSession.pin.take(3)} ${activeLanSession.pin.drop(3)}",
                        style = MaterialTheme.typography.titleMedium,
                        fontFamily = FontFamily.Monospace,
                    )
                }
            },
            confirmButton = {
                TextButton(onClick = { showExpandedLanQr = false }) {
                    Text("Close")
                }
            },
        )
    }
}

@Composable
private fun LanQrCanvas(
    matrix: QrCodeEncoder.QrMatrix,
    sizeDp: Int,
    onClick: () -> Unit,
) {
    Box(
        contentAlignment = Alignment.Center,
        modifier =
            Modifier
                .size(sizeDp.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(Color.White)
                .clickable(onClick = onClick)
                .padding(8.dp),
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val totalModules = matrix.size + 8
            val cellSize = floor(size.minDimension / totalModules).coerceAtLeast(1f)
            val gridSize = cellSize * totalModules
            val origin = floor((size.minDimension - gridSize) / 2f)
            drawRect(color = Color.White, size = size)
            for (y in 0 until matrix.size) {
                for (x in 0 until matrix.size) {
                    if (matrix.get(x, y)) {
                        drawRect(
                            color = Color.Black,
                            topLeft = Offset(origin + (x + 4) * cellSize, origin + (y + 4) * cellSize),
                            size = Size(cellSize, cellSize),
                        )
                    }
                }
            }
        }
    }
}

private fun formatSecondsCountdown(secondsLeft: Int): String {
    val clamped = secondsLeft.coerceAtLeast(0)
    val mins = clamped / 60
    val secs = clamped % 60
    return "$mins:${secs.toString().padStart(2, '0')}"
}
