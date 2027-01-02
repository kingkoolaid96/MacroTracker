package dev.koolaid.macrotracker.rewrite

private const val key="weight:2027-01-01"
private const val local="[\"151.0\"]"
private const val other="[\"152.0\"]"
fun main(){
    val state=SyncLedger.open(null,"owner")
    check(!state.enabled && !state.status(emptyMap()).bound)
    state.enable()
    val live=mutableMapOf(key to local)
    val one=state.prepare(live).single()
    val retry=SyncLedger.open(state.encode(),"owner")
    check(retry.prepare(live).single()==one && one.base==0L)
    check(runCatching{SyncLedger.open(state.encode(),"different")}.isFailure)
    println("Durable pending operation and owner binding passed")

    fun ack(op: SyncOp, rev: Long, value: String?, ok: Boolean) =
        SyncPage(listOf(SyncAck(op.op, ok, SyncRow(op.id, rev, value))), emptyList(), 0, false)
    live[key]=other
    retry.accept(ack(one,1,local,true),live)
    val next=retry.prepare(live).single()
    check(next.base==1L && next.value==other && next.op!=one.op)
    retry.accept(ack(next,2,null,false),live)
    val recovered=SyncLedger.open(retry.encode(),"owner")
    val choice=recovered.status(live).conflicts.single()
    check(choice.remote==null && choice.local==other && recovered.prepare(live).isEmpty())
    live[key]=local
    check(runCatching { recovered.resolve(live,choice,false) }.isFailure)
    recovered.resolve(live,recovered.status(live).conflicts.single(),true)
    check(recovered.prepare(live).single().base==2L)
    val remoteChoice=SyncLedger.open(retry.encode(),"owner")
    live[key]=other
    remoteChoice.resolve(live,choice,false)
    check(live.isEmpty() && remoteChoice.prepare(live).isEmpty())
    val fresh=SyncLedger.open(null,"owner");fresh.enable()
    val food="food:"+java.util.UUID.randomUUID()
    val foreign=SyncRow(food,3,"portion")
    fresh.accept(SyncPage(emptyList(),listOf(SyncRow(key,2,local),foreign),3,false),live)
    check(live[key]==local && live[food]=="portion" && fresh.cursor==3L)
    live.remove(key)
    fresh.accept(SyncPage(emptyList(),listOf(SyncRow(key,4,other),SyncRow(food,5,null)),5,false),live)
    check(live.isEmpty() && fresh.status(live).conflicts.single().remote==other)
    val pending = fresh.prepare(mapOf(food to "new")).single()
    fresh.failed = true
    fresh.lastSuccess = 123
    val before = fresh.encode()
    val paused = checkNotNull(SyncLedger.pauseOffline(before))
    check(SyncLedger.pauseOffline(null) == null && SyncLedger.pauseOffline(paused) == null)
    check(org.json.JSONObject(before).put("enabled", false).similar(org.json.JSONObject(paused)))
    check(runCatching { SyncLedger.open(paused, "different") }.isFailure)
    val reopened = SyncLedger.open(paused, "owner")
    check(!reopened.enabled && reopened.status(live).pending == 1)
    reopened.enable()
    check(reopened.prepare(live).single() == pending)
    println("Offline pause retained binding, conflict, cursor and exact retry after reopen")
    fresh.pause();check(runCatching { fresh.prepare(live) }.isFailure)
    println("Edits during retry, tombstones, conflict decisions, pagination and stale choices passed")
}
