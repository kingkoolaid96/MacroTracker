package dev.koolaid.macrotracker.rewrite

import android.app.*
import android.content.*
import android.graphics.*
import android.text.InputType
import android.view.*
import android.widget.*
import kotlin.concurrent.thread

internal fun Main.login(after: () -> Unit) {
    val form = stack()
    form.setPadding(px(18), px(8), px(18), 0)
    form.label(
        "Only needed to publish a product. Your password goes to Open Food Facts and is never saved. The session stays in memory.",
        14,
        dim,
    )
    val name = form.field("OFF username (not email)", "", false)
    val password = form.field("Password", "", false)
    password.inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
    password.isSaveEnabled = false
    password.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
    val dialog =
        AlertDialog.Builder(this)
            .setTitle("Open Food Facts")
            .setView(form)
            .setNegativeButton("Cancel", null)
            .setPositiveButton("Sign in", null)
            .show()
    dialog.getButton(-1).setOnClickListener {
        val user = name.str()
        val secret = password.text.toString()
        if (user.isEmpty() || secret.isEmpty()) {
            toast("Enter your username and password")
            return@setOnClickListener
        }
        if ('@' in user) {
            name.error = "Use your OFF username, not your email address"
            return@setOnClickListener
        }
        password.text.clear()
        dialog.dismiss()
        task(
            "Signing in…",
            "Could not reach Open Food Facts or read its response. Try again later.",
            { off.login(user, secret) },
        ) {
            account = it
            toast("Signed in as " + it.user)
            after()
        }
    }
}

internal fun Main.barcodeMenu() {
    val form = stack()
    form.setPadding(px(20), 0, px(20), 0)
    form.label(
        "Photograph the full barcode in focus. If it isn’t saved here, only the number goes to Open Food Facts.",
        14,
        dim,
    )
    val digits = form.field("Or enter barcode digits", restored?.barcode.orEmpty())
    digits.inputType = InputType.TYPE_CLASS_NUMBER
    val d =
        AlertDialog.Builder(this)
            .setTitle("Scan barcode")
            .setView(form)
            .setPositiveButton("Camera") { _, _ -> takeLabel(32) }
            .setNeutralButton("Photo") { _, _ ->
                startActivityForResult(
                    Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "image/*"
                    },
                    33,
                )
            }
            .setNegativeButton("Look up", null)
            .show()
    barcodeDraft = { digits.text.toString() }
    d.setOnDismissListener { barcodeDraft = null }
    d.getButton(-2).setOnClickListener {
        val code = barcode(digits.str())
        if (code == null) digits.error = "Check the full barcode and last digit"
        else {
            d.dismiss()
            lookupCode(code)
        }
    }
}

internal fun Main.readBarcode(uri: android.net.Uri) {
    task(
        "Reading barcode…",
        "Could not open the photo. Try entering the digits.",
        {
            try {
                val picture = applicationContext.photoBitmap(uri)
                val w = picture.width
                val h = picture.height
                val pixels = IntArray(w * h)
                picture.getPixels(pixels, 0, w, 0, 0, w, h)
                picture.recycle()
                decodeCode(pixels, w, h)
            } finally {
                if (uri == captureUri) capture().delete()
            }
        },
    ) { code ->
        if (code == null) {
            toast("No readable UPC or EAN. Retake or type the digits.")
            barcodeMenu()
        } else lookupCode(code)
    }
}

internal fun Main.lookupCode(code: String) {
    val saved = db.foods(null, true).find { it.code == code }
    if (saved != null) {
        toast("Found in My foods")
        edit(saved.copy(meal = meal, id = 0))
        return
    }
    task(
        "Checking Open Food Facts…",
        "Could not check barcode.",
        { runCatching { off.find(code) } },
    ) { answer ->
        val p = answer.getOrNull()
        val food = p?.food
        if (food != null) {
            edit(food.copy(meal = meal), source = "Open Food Facts · per 100 g")
            return@task
        }
        val reason =
            when {
                answer.isFailure ->
                    "OFF unavailable. You can save this barcode offline and check again later."
                p == null -> "No match on Open Food Facts. Add the nutrition from the package."
                else -> "Found ${p.name}, but calories are missing. Enter the label locally."
            }
        AlertDialog.Builder(this)
            .setTitle(code)
            .setMessage(reason)
            .setPositiveButton("Scan label") { _, _ -> scanMenu(code, p?.name.orEmpty()) }
            .setNeutralButton("Manual") { _, _ ->
                edit(Food(p?.name.orEmpty(), meal, code = code), source = "Package label")
            }
            .setNegativeButton("Cancel", null)
            .show()
    }
}

internal fun Main.offer(f: Food) {
    task(
        "Checking for an existing product…",
        "OFF unavailable. Your food is still saved locally.",
        { off.find(f.code) },
    ) { existing ->
        if (existing != null) {
            toast("Already on Open Food Facts. No changes made.")
            return@task
        }
        if (account == null) login { review(f) } else review(f)
    }
}

internal fun Main.review(f: Food) {
    val session = account ?: return
    val values = contribution(f)
    val details = buildString {
        append("Public contribution as " + session.user + "\n\n")
        append(f.title + "\nBarcode " + f.code + "\nPer " + values["serving_size"] + " serving\n")
        nutrients.forEachIndexed { i, k ->
            val key = "nutriment_" + k
            values[key]?.let { append(names[i] + ": " + it + " " + values[key + "_unit"] + "\n") }
        }
        append(
            "\nCheck the English product name, barcode and values against the package. Publish only data you verified. Photos, meals and your diary stay private."
        )
    }
    confirm(details, "Publish to OFF") {
        task(
            "Publishing…",
            "Publication unconfirmed. Check OFF before retrying.",
            { off.publish(f, session) },
        ) {
            toast(
                if (it) "Product submitted to Open Food Facts"
                else "Already on OFF. No changes made."
            )
        }
    }
}

internal fun Main.scanMenu(code: String = "", name: String = "") {
    pendingCode = code
    pendingName = name
    AlertDialog.Builder(this)
        .setTitle("Scan nutrition label")
        .setMessage(
            "Fill the frame with one English nutrition panel. Include the serving weight and calories. Keep it upright and avoid glare. Photos are read on this device."
        )
        .setPositiveButton("Camera") { _, _ -> takeLabel() }
        .setNeutralButton("Choose photo") { _, _ ->
            startActivityForResult(
                Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "image/*"
                },
                31,
            )
        }
        .setNegativeButton("Cancel", null)
        .show()
}

internal fun Main.takeLabel(request: Int = 30) {
    runCatching {
            capture().delete()
            startActivityForResult(
                Intent(android.provider.MediaStore.ACTION_IMAGE_CAPTURE).apply {
                    putExtra(android.provider.MediaStore.EXTRA_OUTPUT, captureUri)
                    clipData = ClipData.newRawUri("Nutrition label", captureUri)
                    addFlags(
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                            Intent.FLAG_GRANT_READ_URI_PERMISSION
                    )
                },
                request,
            )
        }
        .onFailure { toast("Camera unavailable. Choose a photo instead.") }
}

internal fun Main.recognize(uri: android.net.Uri) {
    val spinner =
        AlertDialog.Builder(this)
            .setTitle("Reading nutrition label…")
            .setView(ProgressBar(this))
            .setNegativeButton("Cancel", null)
            .show()
    thread {
        val result = runCatching { applicationContext.readLabel(uri) }
        if (uri == captureUri) capture().delete()
        runOnUiThread {
            if (isDestroyed || isFinishing || !spinner.isShowing) return@runOnUiThread
            spinner.dismiss()
            result
                .onSuccess { (picture, text) ->
                    val label = parseLabel(text)
                    edit(
                        Food(
                            pendingName,
                            meal,
                            label.grams ?: 0.0,
                            1.0,
                            2,
                            label.values,
                            code = pendingCode,
                        ),
                        photo = picture,
                        scan = label,
                    )
                }
                .onFailure {
                    AlertDialog.Builder(this)
                        .setMessage("Couldn’t read this photo. Try a clear close-up of the label.")
                        .setPositiveButton("Try again") { _, _ ->
                            scanMenu(pendingCode, pendingName)
                        }
                        .setNegativeButton("Enter manually") { _, _ ->
                            edit(
                                Food(pendingName, meal, code = pendingCode),
                                source = "Package label",
                            )
                        }
                        .show()
                }
        }
    }
}
