"""Source guards for the secure access dialog; run from the app root."""
from pathlib import Path

path = Path("src/ui/CoachAccess.kt")
assert path.exists(), "Missing coaching access dialog"
s = path.read_text()


def ordered(section, *parts):
    for part in parts:
        assert part in section, f"Missing or out of order: {part}"
        section = section.split(part, 1)[1]


ordered(s, "fun Main.coachAccess(session: AccountSession)", "FLAG_SECURE",
        "IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS", "setOnDismissListener",
        "clearScreen()", "main.refreshCoaches()", "dialog.show()")
ordered(s, 'header.action("×") { dialog.dismiss() }', 'contentDescription = "Close diary access"',
        'LinearLayout.LayoutParams(px(48), px(48))', 'root.addView(header)', 'root.addView(scroll)',
        'dialog.setContentView(root)', 'heading.text = title')
assert 'action("Close")' not in s and 'dialog.setContentView(scroll)' not in s
ordered(s, "fun clearScreen()", "removeAllViews()")
ordered(s, "thread {", "runCatching", "main.runOnUiThread", "if (!live()", "result.fold")
ordered(s, "api.list()", 'action("Refresh")', "reload()")
for forbidden in ("SharedPreferences", "ClipboardManager", "Log.", "main.db", "printStackTrace"):
    assert forbidden not in s, forbidden

ordered(s, 'action("Invite a coach")', 'action("Enter coach code")')
ordered(s, "isSaveEnabled = false", "IME_FLAG_NO_PERSONALIZED_LEARNING")
ordered(s, 'inviteForm()', 'Coach’s username', '"viewer"', '"editor"',
        'accountUsername(recipient.text.toString())', 'recipient.error = USERNAME_RULES',
        'reviewInvitation(username, role)', 'label(username', 'label(rights(role))',
        'api.invite(username, role)', '15 minutes', 'label(invite.code')
ordered(s, 'code.text.clear()', 'api.preview(value)', 'label(preview.owner',
        'label(rights(preview.role))', 'action("Accept invitation"', 'api.accept(value)')
for scope in ('food', 'portions', 'totals', 'weight', 'goals', 'history', 'edit or delete'):
    assert scope in s.lower(), scope

row = s.split("private fun linkPanel(")[-1]
ordered(row, 'link.side == "owner"', '"invited"', '"accepted"', '"active"',
        'label(rights(link.role))', 'if (owner)', 'link.state == "accepted"',
        'api.confirm(link.id, link.role)', 'link.state == "active"',
        'api.change(link.id, next)', 'api.revoke(link.id)', 'link.side == "coach"',
        'api.leave(link.id)')
ordered(row, 'label(link.coach', 'label(rights(role))', 'action("Confirm', 'request(')
assert "Pending" in row and "No access" in row
profiles = Path("src/ui/CoachProfiles.kt").read_text()
assert 'page.action(link.owner)' in profiles and 'screen(link.owner, true)' in profiles
assert '${event.actor}' in Path("src/ui/Changes.kt").read_text()
print("Coach access dialog source guards passed")
