package com.quizradar.app.ui

import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.collectAsState
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import com.quizradar.app.core.QuizRadarEngine
import com.quizradar.app.model.AppSnapshotModel
import com.quizradar.app.model.AssessmentModel
import com.quizradar.app.model.CourseModel
import com.quizradar.app.model.DashboardSummaryModel
import com.quizradar.app.model.ScheduleDataModel
import com.quizradar.app.model.StudyTasksPayloadModel
import com.quizradar.app.ui.detail.CourseEditorSheet
import com.quizradar.app.ui.detail.GradeEditorSheet
import com.quizradar.app.ui.detail.buildUnlinkedCourseCodeOptions
import com.quizradar.app.ui.screens.FocusScreen
import com.quizradar.app.ui.screens.isGeneralAnnouncementNotice
import com.quizradar.app.ui.theme.QuizRadarTheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.time.LocalDate

@RunWith(RobolectricTestRunner::class)
class FeedbackFixesRegressionTest {
    @get:Rule
    val composeTestRule = createComposeRule()

    @Test
    fun isGeneralAnnouncementNotice_filtersGenericUndatedNotices() {
        assertTrue(isGeneralAnnouncementNotice(dateIso = null, topics = emptyList()))
        assertTrue(
            isGeneralAnnouncementNotice(
                dateIso = null,
                topics = listOf("Announced syllabus material from email"),
            ),
        )
        assertFalse(
            isGeneralAnnouncementNotice(
                dateIso = null,
                topics = listOf("Trees & Graphs"),
            ),
        )
        assertFalse(
            isGeneralAnnouncementNotice(
                dateIso = LocalDate.of(2026, 11, 20),
                topics = listOf("Announced syllabus material"),
            ),
        )
    }

    @Test
    fun buildUnlinkedCourseCodeOptions_mergesCoreAndSnapshotCodesAndExcludesRegistered() {
        val snapshot =
            AppSnapshotModel(
                schedule =
                    ScheduleDataModel(
                        courses =
                            listOf(
                                CourseModel(
                                    id = "CS101",
                                    name = "Intro to CS",
                                    aliases = listOf("COMP101"),
                                ),
                            ),
                    ),
                assessments =
                    listOf(
                        AssessmentModel(id = "a1", title = "Quiz 1", courseId = "CSE354"),
                        AssessmentModel(id = "a2", title = "Quiz 2", courseId = "cse354"),
                        AssessmentModel(id = "a3", title = "Quiz 3", courseId = "CS101"),
                    ),
                dashboard = DashboardSummaryModel(referenceDate = LocalDate.of(2026, 11, 20)),
                tasks = StudyTasksPayloadModel(),
            )

        val (codes, counts) =
            buildUnlinkedCourseCodeOptions(
                snapshot = snapshot,
                coreUnlinkedCodes = listOf("ECE210", "COMP101", "CSE354"),
            )

        assertEquals(listOf("CSE354", "ECE210"), codes)
        assertEquals(mapOf("CSE354" to 2), counts)
    }

    @OptIn(ExperimentalMaterial3Api::class)
    @Test
    fun gradeEditorSheet_validatesScoreExceedingMax() {
        var saveCalled = false
        val assessment =
            AssessmentModel(
                id = "q-grade-invalid",
                title = "Midterm Exam",
                courseId = "CS101",
                courseName = "Intro to CS",
            )

        composeTestRule.setContent {
            QuizRadarTheme {
                val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
                GradeEditorSheet(
                    assessment = assessment,
                    gradeRecord = null,
                    sheetState = sheetState,
                    onDismiss = {},
                    onSaveGrade = { _, _, _ ->
                        saveCalled = true
                        GradeSaveResult.Saved
                    },
                    onOpenFullDetails = {},
                )
            }
        }

        composeTestRule.onNodeWithText("Score").performScrollTo().performTextInput("25")
        composeTestRule.onNodeWithText("Max").performScrollTo().performTextInput("20")
        composeTestRule
            .onNodeWithText("Save Grade")
            .performScrollTo()
            .performSemanticsAction(SemanticsActions.OnClick)
        composeTestRule.waitForIdle()
        composeTestRule
            .onNodeWithText("Achieved score cannot exceed max score")
            .performScrollTo()
            .assertIsDisplayed()
        assertFalse(saveCalled)
    }

    @OptIn(ExperimentalMaterial3Api::class)
    @Test
    fun gradeEditorSheet_savesValidGradeAndWeight() {
        var savedTuple: Triple<Double?, Double?, Double?>? = null
        val assessment =
            AssessmentModel(
                id = "q-grade-valid",
                title = "Midterm Exam",
                courseId = "CS101",
                courseName = "Intro to CS",
            )

        composeTestRule.setContent {
            QuizRadarTheme {
                val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
                GradeEditorSheet(
                    assessment = assessment,
                    gradeRecord = null,
                    sheetState = sheetState,
                    onDismiss = {},
                    onSaveGrade = { achieved, max, weight ->
                        savedTuple = Triple(achieved, max, weight)
                        GradeSaveResult.Saved
                    },
                    onOpenFullDetails = {},
                )
            }
        }

        composeTestRule.onNodeWithText("Score").performScrollTo().performTextInput("18")
        composeTestRule.onNodeWithText("Max").performScrollTo().performTextInput("20")
        composeTestRule.onNodeWithText("Weight %").performScrollTo().performTextInput("15")
        composeTestRule
            .onNodeWithText("Save Grade")
            .performScrollTo()
            .performSemanticsAction(SemanticsActions.OnClick)
        composeTestRule.waitUntil(timeoutMillis = 2_000) { savedTuple != null }

        assertEquals(Triple(18.0, 20.0, 15.0), savedTuple)
    }

    @Test
    fun focusScreen_cadenceStripSwitchesModes_andReviewFiltersAndCollapsesPastExams() {
        val testDate = LocalDate.parse("2026-10-25")
        val engine = QuizRadarEngine.createInMemory(coreDispatcher = Dispatchers.Unconfined)

        runBlocking {
            engine.upsertCourse(
                """{ "id": "CS101", "name": "Intro to CS", "color": "#1a73e8" }""",
                "[]",
                testDate,
            )
            engine.upsertCourse(
                """{ "id": "MATH201", "name": "Linear Algebra", "color": "#0b8043" }""",
                "[]",
                testDate,
            )
            engine.replaceAssessments(
                """
                [
                    {
                        "id": "cs-upcoming",
                        "title": "CS Midterm",
                        "course_id": "CS101",
                        "course_name": "Intro to CS",
                        "assessment_type": "Midterm Exam",
                        "date_iso": "2026-11-02",
                        "is_upcoming": true,
                        "topics": ["Recursion"]
                    },
                    {
                        "id": "math-upcoming",
                        "title": "Eigenvalues Quiz",
                        "course_id": "MATH201",
                        "course_name": "Linear Algebra",
                        "assessment_type": "Class Quiz",
                        "date_iso": "2026-11-05",
                        "is_upcoming": true,
                        "topics": ["Matrix Norms"]
                    },
                    {
                        "id": "cs-past",
                        "title": "Diagnostic Quiz",
                        "course_id": "CS101",
                        "course_name": "Intro to CS",
                        "assessment_type": "Class Quiz",
                        "date_iso": "2026-10-10",
                        "is_upcoming": false,
                        "topics": ["Loops"]
                    }
                ]
                """.trimIndent(),
                testDate,
            )
        }

        val viewModel = QuizRadarViewModel(engine, coreDispatcher = Dispatchers.Main.immediate) { testDate }
        viewModel.loadState()

        composeTestRule.setContent {
            QuizRadarTheme {
                when (val state = viewModel.uiState.collectAsState().value) {
                    is UiState.Ready -> FocusScreen(snapshot = state.snapshot, viewModel = viewModel)
                    else -> Unit
                }
            }
        }
        composeTestRule.waitForIdle()

        // Clicking bottom Short Break tile switches Pomodoro countdown to 05:00
        composeTestRule.onNodeWithText("Short Break").performScrollTo().performClick()
        composeTestRule.waitForIdle()
        composeTestRule.onNodeWithText("05:00").assertExists()

        // Switch to Review segment: upcoming courses + collapsible past exams render cleanly
        composeTestRule.onNodeWithText("Review").performClick()
        composeTestRule.waitForIdle()

        composeTestRule.onNodeWithText("All courses").assertIsDisplayed()
        composeTestRule.onNodeWithText("CS Midterm").assertIsDisplayed()
        composeTestRule.onNodeWithText("Eigenvalues Quiz").assertIsDisplayed()
        composeTestRule.onNodeWithText("Diagnostic Quiz").assertDoesNotExist()
        composeTestRule.onNodeWithText("Past exams (1)").performClick()
        composeTestRule.waitForIdle()
        composeTestRule.onNodeWithText("Diagnostic Quiz").assertExists()

        // Filter by Linear Algebra shows only MATH201 exam
        composeTestRule.onNodeWithText("Linear Algebra").performClick()
        composeTestRule.waitForIdle()
        composeTestRule.onNodeWithText("Eigenvalues Quiz").assertIsDisplayed()
        composeTestRule.onNodeWithText("CS Midterm").assertDoesNotExist()
    }

    @OptIn(ExperimentalMaterial3Api::class)
    @Test
    fun courseEditorSheet_selectsUnlinkedCodeFromDropdown_andAllowsCustomAlias() {
        var savedCourse: CourseModel? = null
        composeTestRule.setContent {
            QuizRadarTheme {
                val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
                CourseEditorSheet(
                    course = null,
                    initialSlots = emptyList(),
                    sheetState = sheetState,
                    onDismiss = {},
                    onSave = { course, _ -> savedCourse = course },
                    unlinkedCourseCodes = listOf("CSE354"),
                    unlinkedCodeCounts = mapOf("CSE354" to 2),
                )
            }
        }

        composeTestRule
            .onNodeWithText("Course Code (e.g. CSE241)")
            .performScrollTo()
            .performTextInput("CS354")
        composeTestRule
            .onNodeWithText("Course Name (e.g. Data Structures)")
            .performScrollTo()
            .performTextInput("Operating Systems")
        composeTestRule
            .onNodeWithText("Select detected unregistered code (1)")
            .performScrollTo()
            .performSemanticsAction(SemanticsActions.OnClick)
        composeTestRule.waitForIdle()
        composeTestRule
            .onNodeWithText("CSE354 (2 items)")
            .performSemanticsAction(SemanticsActions.OnClick)
        composeTestRule.waitForIdle()
        composeTestRule
            .onNodeWithText("Add custom code / alias")
            .performScrollTo()
            .performTextInput("COMP354")
        composeTestRule.waitForIdle()
        composeTestRule
            .onNodeWithText("Add")
            .performScrollTo()
            .performSemanticsAction(SemanticsActions.OnClick)
        composeTestRule.waitForIdle()
        composeTestRule
            .onNodeWithText("Create Course")
            .performScrollTo()
            .performSemanticsAction(SemanticsActions.OnClick)
        composeTestRule.waitUntil(timeoutMillis = 2_000) { savedCourse != null }

        assertEquals("CS354", savedCourse?.id)
        assertEquals(listOf("CSE354", "COMP354"), savedCourse?.aliases)
    }
}
