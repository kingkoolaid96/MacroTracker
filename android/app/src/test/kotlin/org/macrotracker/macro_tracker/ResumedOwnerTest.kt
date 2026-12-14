package org.macrotracker.macro_tracker

import org.junit.Assert.*
import org.junit.Test

class ResumedOwnerTest {
    @Test fun `stopped and destroyed activities never launch installer`() {
        val owners = ResumedOwner<Any>()
        val activity = Any()
        var launched = 0
        owners.resume(activity)
        owners.pause(activity)
        assertEquals("ready_to_install", owners.install { launched++ })
        assertEquals(0, launched)
    }

    @Test fun `finishing resumed activity cannot launch installer`() {
        val owners = ResumedOwner<Any>()
        val activity = Any()
        owners.resume(activity)
        var checked = false
        var launched = false
        assertEquals("ready_to_install", owners.install({ checked = true; false }) { launched = true })
        assertTrue(checked)
        assertFalse(launched)
    }

    @Test fun `replacement activity can install after recreation`() {
        val owners = ResumedOwner<Any>()
        val old = Any()
        val replacement = Any()
        owners.resume(old)
        owners.pause(old)
        owners.resume(replacement)
        owners.pause(old)
        var target: Any? = null
        assertEquals("installer_started", owners.install { target = it })
        assertSame(replacement, target)
    }
}
