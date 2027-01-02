"""Source guards for the optional account dialog. Run from the repository root."""
from pathlib import Path

settings = Path("src/ui/Settings.kt").read_text()
assert 'action("Account") { accountSettings() }' in settings
ui = Path("src/ui/AccountSettings.kt").read_text()


main = Path("src/Main.kt").read_text()
pending = Path("src/account/AccountPending.kt")
assert 'retainAccount()' in main and 'resumeAccount(' in main and 'destroyAccount()' in main
assert 'account' not in main.split('override fun onSaveInstanceState')[1].split('override fun')[0].lower()
logic = pending.read_text()
assert 'Bundle' not in logic and 'SharedPreferences' not in logic
for field in ('account_id', 'token', 'recovery_code'):
    assert f'getString("{field}")' not in ui + logic
    assert f'optString("{field}")' not in ui + logic
    assert f'"{field}"' in logic


def needs(*parts):
    for part in parts:
        assert part in ui, part


needs('FLAG_SECURE', 'isSaveEnabled = false', 'IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS',
      'IME_FLAG_NO_PERSONALIZED_LEARNING', 'server can read', 'No diary sync',
      '"Use this server"', 'AccountApi(address.str()).server')
for unsafe in ('pageDraft', 'SharedPreferences', 'Clipboard', 'Log.', 'db.', '.message', 'printStackTrace'):
    assert unsafe not in ui, unsafe

# Only the selected origin is used for a new login; vault mutations require a live dialog.
forms = Path("src/account/AccountApi.kt").read_text()
for title in ('"Log in"', '"Create account"', '"Recover account"'):
    assert title in forms
needs('signIn(server)', '"Change server"', 'AccountForm.LOGIN',
      'input("Username", InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS)',
      'form.body(username.text.toString(), password.text.toString(), extra?.str())',
      'username.error = USERNAME_RULES', 'form.path, body', 'removes all passkeys',
      'not tied to a username', 'single-use', '24 hours', '15-minute coach code',
      'vault.read()', 'vault.save(session)', 'vault.clear()', '"Log out"',
      '"/v1/logout"', 'discard', 'UnconfirmedPasskeyLogout',
      'Could not confirm server logout', 'Could not remove', 'Could not save',
      'thread {', 'main.runOnUiThread', 'dialog.isShowing', '!main.isDestroyed',
      '!main.isFinishing', 'pending.complete(', 'pending.begin(', 'AccountFailure', '429')
logout = ui.split('private fun logout(')[1]
assert 'vault.clear()' in logout and '"Retry cleanup"' in logout and 'connected(' not in logout
# Exit stays in the header, not in the scrolling action list.
needs('root.addView(header)', 'root.addView(scroll)', 'dialog.setContentView(root)',
      'contentDescription = "Close account"', 'LinearLayout.LayoutParams(px(48), px(48))',
      'action("×")', 'closeButton.visibility = if (dismissible) View.VISIBLE else View.GONE',
      'dialog.setCancelable(dismissible)')
assert ui.index('root.addView(header)') < ui.index('root.addView(scroll)')
assert 'action("Close")' not in ui
for name in ('waiting', 'recovery', 'retryCleanup'):
    assert 'dismissible = false' in ui.split('private fun ' + name + '(')[1].split('private fun ')[0], name
assert 'pending.remember' in ui and 'pending.detach()' in ui
assert '.call(' not in ui.split('private fun chooseServer')[1].split('private fun ')[0]

# Registration and recovery rotate a one-time secret, even if vault.save fails.
needs('AccountForm.REGISTER -> input("Invite code")',
      'AccountForm.RECOVER -> input("Recovery code")', '"New password"',
      '"I saved the code"', 'label(code,', 'codePointCount', '12 characters')
assert logic.count('"recovery_code"') == 1
assert 'vault.save(session)' in ui and 'vault.save(' not in ui.replace('vault.save(session)', '')

# Session management never accepts an editable server or token.
needs('action("Devices")', '"GET", "/v1/devices", token = session.token',
      'getJSONArray("devices")', 'getBoolean("current")', '"expires_at"', '"This device"',
      '"Revoke"', '"DELETE", "/v1/devices/$id", token = session.token',
      'id.matches(', 'if (!device.current)', '"Cancel"', '"Back to account"')

needs('AccountPasskeys.available(main)', '"Log in with passkey"', '"Link passkey"',
      'AccountPasskeys.login(main, server)', 'AccountPasskeys.enroll(main, session.server, session.token)',
      'session.server == server', 'pending.close()')
# A permanently unreadable key must not trap users or implicitly discard the session.
needs('"Forget saved sign-in"', '"Forget on this device?"', '"Forget"',
      'private val vault by lazy', 'This cannot revoke the session', '"Retry"')
needs("trusted Android profile", "only you use", "After logout", "read and export your local diary")
for entry, action in (("signIn", "action(form.title"), ("connected", 'action("Log out")'), ("restore", 'action("Forget")')):
    body = ui.split(f"private fun {entry}(")[1].split("private fun ")[0]
    assert 'label(PROFILE_NOTICE)' in body.split(action)[0], entry
print("Account UI source guards passed")
