package dev.koolaid.macrotracker.rewrite

// Owner diary only. Absence of a record value denotes a tombstone, never zero.
data class SyncOp(val id: String, val op: String, val base: Long, val value: String?)
data class SyncRow(val id: String, val rev: Long, val value: String?)
data class SyncAck(val op: String, val applied: Boolean, val row: SyncRow)
data class SyncPage(val acks: List<SyncAck>, val changes: List<SyncRow>, val cursor: Long, val more: Boolean)
data class SyncBatch(val cursor: Long, val ops: List<SyncOp>)
data class SyncConflict(val id: String, val local: String?, val remote: String?, val rev: Long)
data class SyncStatus(val bound: Boolean, val enabled: Boolean, val pending: Int, val conflicts: List<SyncConflict>, val lastSuccess: Long, val failed: Boolean)
fun AccountSession.syncOwner(): String = "$server|$accountId"
