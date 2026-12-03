package com.quizradar.app.ui.detail

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.defaultMinSize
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
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.SheetState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.quizradar.app.model.AssessmentModel
import com.quizradar.app.model.GradeRecordModel
import com.quizradar.app.ui.GradeSaveResult
import com.quizradar.app.ui.icons.Icons
import com.quizradar.app.ui.screens.formatScore
import com.quizradar.app.ui.theme.PillButtonContentPadding
import com.quizradar.app.ui.theme.PillButtonMinHeight
import com.quizradar.app.ui.theme.filledPill
import com.quizradar.app.ui.theme.quietTextFieldColors
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

/**
 * Concise grade-entry modal bottom sheet opened from Grade Center items.
 * Edits Score / Max / Weight % directly without forcing the full assessment
 * detail window; offers a secondary link to open the full assessment sheet.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun GradeEditorSheet(
    assessment: AssessmentModel,
    gradeRecord: GradeRecordModel?,
    sheetState: SheetState,
    onDismiss: () -> Unit,
    onSaveGrade: suspend (achieved: Double?, max: Double?, weight: Double?) -> GradeSaveResult,
    onOpenFullDetails: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val scope = rememberCoroutineScope()
    val statusBarPadding = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()

    val initialAchieved = gradeRecord?.achievedScore ?: assessment.achievedScore
    val initialMax = gradeRecord?.maxScore ?: assessment.maxScore
    val initialWeight = gradeRecord?.weightagePercent ?: assessment.weightagePercent

    var scoreInput by remember(assessment.id) {
        mutableStateOf(initialAchieved?.let(::formatScore) ?: "")
    }
    var maxInput by remember(assessment.id) {
        mutableStateOf(initialMax?.let(::formatScore) ?: "")
    }
    var weightInput by remember(assessment.id) {
        mutableStateOf(initialWeight?.let(::formatScore) ?: "")
    }
    var gradeError by remember(assessment.id) { mutableStateOf<String?>(null) }
    var saveFailedMsg by remember(assessment.id) { mutableStateOf<String?>(null) }
    var isSaving by remember(assessment.id) { mutableStateOf(false) }

    val parsedScore = scoreInput.trim().toDoubleOrNull()
    val parsedMax = maxInput.trim().toDoubleOrNull()
    val liveSummary =
        if (parsedScore != null && parsedMax != null && parsedMax > 0.0 && parsedScore >= 0.0 && parsedScore <= parsedMax) {
            val pct = ((parsedScore / parsedMax) * 100.0).roundToInt()
            "${formatScore(parsedScore)} / ${formatScore(parsedMax)} ($pct%)"
        } else {
            "Not marked yet"
        }

    val hasExistingGrade = initialAchieved != null || initialMax != null || initialWeight != null
    val courseLabel = assessment.courseName?.takeIf { it.isNotBlank() } ?: assessment.courseId ?: "General"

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
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.Top,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = assessment.title,
                        style = MaterialTheme.typography.titleLarge,
                        color = MaterialTheme.colorScheme.onSurface,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Spacer(modifier = Modifier.height(4.dp))
                    Text(
                        text = "$courseLabel · ${assessment.assessmentType}",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                IconButton(onClick = onDismiss, modifier = Modifier.size(48.dp)) {
                    Icon(
                        imageVector = Icons.Default.Close,
                        contentDescription = "Close grade editor",
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }

            Spacer(modifier = Modifier.height(14.dp))

            Row(
                modifier =
                    Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.45f))
                        .padding(horizontal = 14.dp, vertical = 12.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = "Grade summary",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                Text(
                    text = liveSummary,
                    style =
                        MaterialTheme.typography.titleMedium.copy(
                            fontWeight = FontWeight.Bold,
                            fontFeatureSettings = "tnum",
                        ),
                    color =
                        if (liveSummary == "Not marked yet") {
                            MaterialTheme.colorScheme.onSurfaceVariant
                        } else {
                            MaterialTheme.colorScheme.primary
                        },
                )
            }

            Spacer(modifier = Modifier.height(16.dp))

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                OutlinedTextField(
                    value = scoreInput,
                    onValueChange = {
                        scoreInput = it
                        gradeError = null
                        saveFailedMsg = null
                    },
                    label = { Text("Score") },
                    placeholder = { Text("e.g. 18") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    colors = OutlinedTextFieldDefaults.quietTextFieldColors(),
                    textStyle =
                        MaterialTheme.typography.bodyMedium.copy(
                            fontFeatureSettings = "tnum",
                        ),
                    singleLine = true,
                    modifier = Modifier.weight(1f),
                )
                OutlinedTextField(
                    value = maxInput,
                    onValueChange = {
                        maxInput = it
                        gradeError = null
                        saveFailedMsg = null
                    },
                    label = { Text("Max") },
                    placeholder = { Text("e.g. 20") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    colors = OutlinedTextFieldDefaults.quietTextFieldColors(),
                    textStyle =
                        MaterialTheme.typography.bodyMedium.copy(
                            fontFeatureSettings = "tnum",
                        ),
                    singleLine = true,
                    modifier = Modifier.weight(1f),
                )
                OutlinedTextField(
                    value = weightInput,
                    onValueChange = {
                        weightInput = it
                        gradeError = null
                        saveFailedMsg = null
                    },
                    label = { Text("Weight %") },
                    placeholder = { Text("e.g. 15") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    colors = OutlinedTextFieldDefaults.quietTextFieldColors(),
                    textStyle =
                        MaterialTheme.typography.bodyMedium.copy(
                            fontFeatureSettings = "tnum",
                        ),
                    singleLine = true,
                    modifier = Modifier.weight(1f),
                )
            }

            val displayedError = gradeError ?: saveFailedMsg?.let { "Grade not saved: $it" }
            if (displayedError != null) {
                Spacer(modifier = Modifier.height(8.dp))
                Text(
                    text = displayedError,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.error,
                )
            }

            Spacer(modifier = Modifier.height(16.dp))

            Button(
                onClick = {
                    val score = scoreInput.trim().toDoubleOrNull()
                    val max = maxInput.trim().toDoubleOrNull()
                    val weight = weightInput.trim().toDoubleOrNull()

                    if (scoreInput.isNotBlank() && score == null) {
                        gradeError = "Invalid score"
                        return@Button
                    }
                    if (maxInput.isNotBlank() && max == null) {
                        gradeError = "Invalid max score"
                        return@Button
                    }
                    if (score != null && score < 0.0) {
                        gradeError = "Score cannot be negative"
                        return@Button
                    }
                    if (max != null && max <= 0.0) {
                        gradeError = "Max score must be > 0"
                        return@Button
                    }
                    if (score != null && max != null && score > max) {
                        gradeError = "Achieved score cannot exceed max score"
                        return@Button
                    }
                    if (weightInput.isNotBlank() && weight == null) {
                        gradeError = "Invalid weight"
                        return@Button
                    }
                    if (weight != null && (weight < 0.0 || weight > 100.0)) {
                        gradeError = "Weight must be between 0% and 100%"
                        return@Button
                    }

                    gradeError = null
                    saveFailedMsg = null
                    isSaving = true
                    scope.launch {
                        when (val result = onSaveGrade(score, max, weight)) {
                            is GradeSaveResult.Saved -> {
                                isSaving = false
                                onDismiss()
                            }
                            is GradeSaveResult.Failed -> {
                                isSaving = false
                                saveFailedMsg = result.message
                            }
                        }
                    }
                },
                enabled = !isSaving,
                colors = ButtonDefaults.filledPill(),
                contentPadding = PillButtonContentPadding,
                modifier = Modifier.fillMaxWidth().defaultMinSize(minHeight = PillButtonMinHeight),
            ) {
                Icon(
                    imageVector = Icons.Outlined.Save,
                    contentDescription = null,
                    modifier = Modifier.size(16.dp),
                )
                Spacer(modifier = Modifier.width(8.dp))
                Text(
                    text = if (isSaving) "Saving…" else "Save Grade",
                    style = MaterialTheme.typography.labelLarge,
                )
            }

            Spacer(modifier = Modifier.height(8.dp))

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement =
                    if (hasExistingGrade) Arrangement.SpaceBetween else Arrangement.End,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (hasExistingGrade) {
                    TextButton(
                        onClick = {
                            if (isSaving) return@TextButton
                            gradeError = null
                            saveFailedMsg = null
                            isSaving = true
                            scope.launch {
                                when (val result = onSaveGrade(null, null, null)) {
                                    is GradeSaveResult.Saved -> {
                                        isSaving = false
                                        onDismiss()
                                    }
                                    is GradeSaveResult.Failed -> {
                                        isSaving = false
                                        saveFailedMsg = result.message
                                    }
                                }
                            }
                        },
                        enabled = !isSaving,
                        modifier = Modifier.defaultMinSize(minHeight = PillButtonMinHeight),
                    ) {
                        Text(
                            text = "Clear grade",
                            style = MaterialTheme.typography.labelLarge,
                            color = MaterialTheme.colorScheme.error,
                        )
                    }
                }
                TextButton(
                    onClick = onOpenFullDetails,
                    enabled = !isSaving,
                    modifier = Modifier.defaultMinSize(minHeight = PillButtonMinHeight),
                ) {
                    Text(
                        text = "View full details",
                        style = MaterialTheme.typography.labelLarge,
                    )
                }
            }

            Spacer(modifier = Modifier.height(16.dp))
        }
    }
}
