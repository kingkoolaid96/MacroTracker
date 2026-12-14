package org.macrotracker.macro_tracker

internal class UpdateGate {
    private var running: UpdateRequest? = null
    private var canceling = false

    @Synchronized
    fun start(args: Any?, installed: Long, permission: Boolean, schedule: (UpdateRequest) -> Unit): String {
        val request = UpdateSecurity.parseRequest(args, installed) ?: return "invalid_request"
        if (canceling) return "update_in_progress"
        val current = running
        if (current != null) {
            return if (current.url == request.url && current.versionCode == request.versionCode &&
                current.sizeBytes == request.sizeBytes && current.sha256.equals(request.sha256, true)) {
                "download_in_progress"
            } else "update_in_progress"
        }
        if (!permission) return "permission_required"
        running = request
        try {
            schedule(request)
            return "scheduled"
        } catch (e: Exception) {
            running = null
            throw e
        }
    }

    @Synchronized
    fun startCancel(schedule: () -> Unit): Boolean {
        if (running != null || canceling) return false
        canceling = true
        try { schedule(); return true } catch (e: Exception) { canceling = false; throw e }
    }

    @Synchronized
    fun finish() { running = null; canceling = false }
}
