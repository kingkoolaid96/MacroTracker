package dev.koolaid.macrotracker.rewrite

import android.app.*
import android.content.*
import android.graphics.*
import android.text.InputType
import android.view.*
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.*

fun EditText.str() = text.toString().trim()

internal fun EditText.num(places: Int = 0) = numericValue(str(), tag as? Double, places)

internal fun EditText.draftText(): String? = if (tag is Double) null else text.toString()

internal fun EditText.bindNumber(original: Double?, places: Int = 0): EditText = apply {
    // Use a numeric keyboard, but keep pasted text intact for validation, including <1 labels.
    setRawInputType(InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_DECIMAL)
    setSelectAllOnFocus(true)
    setText(original?.displayNumber(places).orEmpty())
    tag = original
    addTextChangedListener(
        object : android.text.TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}

            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                tag = null
            }

            override fun afterTextChanged(s: android.text.Editable?) {}
        }
    )
}

internal fun EditText.finishTyping(search: (() -> Unit)? = null) {
    imeOptions = if (search == null) EditorInfo.IME_ACTION_DONE else EditorInfo.IME_ACTION_SEARCH
    setOnEditorActionListener { v, action, event ->
        val enter =
            event?.keyCode == KeyEvent.KEYCODE_ENTER ||
                event?.keyCode == KeyEvent.KEYCODE_NUMPAD_ENTER
        if (
            !enter &&
                action != EditorInfo.IME_ACTION_SEARCH &&
                action != EditorInfo.IME_ACTION_DONE &&
                action != EditorInfo.IME_NULL
        )
            false
        else {
            if (event == null || (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0)) {
                v.context
                    .getSystemService(InputMethodManager::class.java)
                    .hideSoftInputFromWindow(v.windowToken, 0)
                search?.invoke()
            }
            true
        }
    }
}
