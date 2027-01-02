package dev.koolaid.macrotracker.rewrite

import android.app.*
import android.content.*
import android.graphics.*
import android.text.InputType
import android.view.*
import android.widget.*
import java.time.LocalDate
import kotlin.concurrent.thread

internal fun Main.settings() {
    page.action("Account") { accountSettings() }
    page.label("Open Account to pause sync, even when offline.", 14, dim)
    page.panel().apply {
        label("Appearance", 18, ink, true)
        label(if (palette.night) "Moonmeadow" else "Sunmeadow", 14, dim)
        val options = row()
        val current = mode()
        listOf("System", "Light", "Dark").forEach { choice ->
            val active = choice == current
            options
                .action(choice) {
                    if (!active) {
                        if (appearance().edit().putString("mode", choice).commit()) recreate()
                        else toast("Could not save appearance")
                    }
                }
                .apply {
                    isSelected = active
                    background = buttonSkin(active = active)
                    setTextColor(ink)
                }
        }
    }
    page.panel().apply {
        label("Updates  ·  ${installed.versionName}", 17, ink, true)
        val status = label(updates.status, 14, dim)
        val download =
            action("Download update", true) { updates.available?.let { installUpdate(it) } }
        val check = action("Check for updates") { checkUpdates(true) }
        updates.onChange = {
            status.text = updates.status + if (updates.available != null)
                " This is the standard Mark II channel. A newer build may not include coaching or sync."
            else ""
            check.isEnabled = !updates.checking
            download.visibility =
                if (updates.available != null && !updates.checking) View.VISIBLE else View.GONE
        }
        updates.onChange?.invoke()
    }
    page.panel().apply {
        label("Open Food Facts", 18, ink, true)
        val user = account?.user
        if (user == null) {
            label(
                "Search and scan without an account. Sign in to contribute missing products.",
                14,
                dim,
            )
            action("Sign in to OFF") { login { show() } }
        } else {
            label("Signed in as " + user, 15, ink)
            action("Sign out on this device") {
                account = null
                show()
            }
        }
    }
    page.action("Macros & goals  ›") { manageMacros() }
    page.panel().apply {
        label("USDA FoodData Central", 17, ink, true)
        fun status() =
            when {
                !usda.hasSavedKey() -> "No USDA key saved. Optional for Open Food Facts."
                else ->
                    lastUsda?.message
                        ?: "Key saved securely on this device. Search to check the connection."
            }
        val notice = label(status(), 14, dim)
        val key = field("Enter or replace key", restored?.pendingKey.orEmpty(), false)
        pageDraft = { d -> d.pendingKey = key.text.toString() }
        key.inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
        key.isSaveEnabled = false
        key.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
        fun store(value: String) {
            hideKeyboard(key)
            runCatching { if (value.isEmpty()) usda.remove() else usda.save(value) }
                .onSuccess {
                    lastUsda = null
                    key.text.clear()
                    notice.text = status()
                    toast(if (value.isEmpty()) "USDA key removed" else "USDA key saved")
                }
                .onFailure { toast("Could not change the saved key. Please retry.") }
        }
        row().apply {
            action("Save key", true) {
                if (key.str().isEmpty()) toast("Enter a key first") else store(key.str())
            }
            action("Remove key") { confirm("Remove the saved USDA key?", "Remove") { store("") } }
        }
    }
    page.panel().apply {
        label("Local data", 18, ink, true)
        label(
            "Backups include your diary, recent foods, My foods, icons, weights and goals. Save privately. Uninstalling removes local copies.",
            14,
            dim,
        )
        action("Export backup") { confirmExport() }
        val previousBackup = action("Export pre-update backup") { confirmExport(previous = true) }
        previousBackup.visibility = View.GONE
        thread {
            val available = runCatching { hasCheckpoint() }.getOrDefault(false)
            runOnUiThread {
                if (available && !isDestroyed && !isFinishing) previousBackup.visibility = View.VISIBLE
            }
        }
        action("Restore Mark II backup") { document(false) }
    }
}

private fun Main.confirmExport(previous: Boolean = false) {
    confirm(
        "This file contains your health diary, including foods, weights and goals, in plaintext " +
            "(not encrypted). Anyone with access to the file can read it. Cloud storage may " +
            "upload it to other devices or share it with others. Choose a private location.",
        "Export anyway",
    ) { document(true, previous) }
}

private fun Main.document(export: Boolean, previous: Boolean = false) {
    val intent = Intent(if (export) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
    intent.addCategory(Intent.CATEGORY_OPENABLE)
    intent.type = if (export) "application/json" else "*/*"
    if (export)
        intent.putExtra(
            Intent.EXTRA_TITLE,
            "MacroTracker-II-${if(previous)"before-update-" else ""}${LocalDate.now()}.json",
        )
    startActivityForResult(intent, if (previous) 12 else if (export) 10 else 11)
}
