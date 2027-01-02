package dev.koolaid.macrotracker.rewrite

import android.app.*
import android.content.*
import android.graphics.*
import android.view.*
import android.widget.*

// Only in memory across configuration changes. Never write drafts or account data to backups.
internal data class EditorDraft(
    val food: Food,
    val quick: Boolean,
    val photo: Bitmap?,
    val scan: Label?,
    val source: String?,
    val values: List<String?>,
    val meal: String,
    val unit: Int,
    val expanded: Boolean,
    val log: Boolean,
    val scroll: Int,
)

internal class ScreenDraft {
    var editor: EditorDraft? = null
    var goalSnapshot: GoalSnapshot? = null
    var goals: Map<Int, String?>? = null
    var layout: MacroLayout? = null
    var weight: String? = null
    var query = ""
    var search: SearchUi? = null
    var section = 0
    var scroll = 0
    var pendingKey = ""
    var lastUsda: UsdaStatus? = null
    var session: OffSession? = null
    var barcode: String? = null
}
