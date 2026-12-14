import 'package:flutter/material.dart';

/// Credentials are managed by the callbacks; this panel never contacts sources.
class FoodSourceAccessPanel extends StatefulWidget {
  const FoodSourceAccessPanel({
    super.key,
    required this.offUsername,
    required this.usdaKeySet,
    this.usdaKeyUncertain = false,
    required this.onSignIn,
    required this.onSignOut,
    required this.onSaveUsdaKey,
    required this.onClearUsdaKey,
  });

  final String? offUsername;
  final bool usdaKeySet;
  final bool usdaKeyUncertain;
  final Future<void> Function(String username, String password) onSignIn;
  final Future<void> Function() onSignOut;
  final Future<void> Function(String) onSaveUsdaKey;
  final Future<void> Function() onClearUsdaKey;

  @override
  State<FoodSourceAccessPanel> createState() => _FoodSourceAccessPanelState();
}

class _FoodSourceAccessPanelState extends State<FoodSourceAccessPanel> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _usdaKey = TextEditingController();
  String? _offError;
  bool _offBusy = false;
  bool _usdaBusy = false;
  String? _usdaError;

  @override
  void didUpdateWidget(covariant FoodSourceAccessPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.offUsername == null && widget.offUsername != null) {
      _password.clear();
    }
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _usdaKey.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_offBusy || _username.text.trim().isEmpty || _password.text.isEmpty) {
      return;
    }
    setState(() {
      _offError = null;
      _offBusy = true;
    });
    try {
      await widget.onSignIn(_username.text, _password.text);
      if (mounted) _password.clear();
    } catch (_) {
      if (mounted) {
        _password.clear();
        setState(() => _offError = 'Could not sign in. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _offBusy = false);
    }
  }

  Future<void> _signOut() async {
    if (_offBusy) return;
    setState(() {
      _offBusy = true;
      _offError = null;
    });
    try {
      await widget.onSignOut();
    } catch (_) {
      if (mounted) {
        setState(
          () => _offError =
              'Signed out locally; the server session could not be revoked.',
        );
      }
    } finally {
      if (mounted) setState(() => _offBusy = false);
    }
  }

  Future<void> _saveKey() async {
    if (_usdaBusy || _usdaKey.text.trim().isEmpty) return;
    setState(() {
      _usdaBusy = true;
      _usdaError = null;
    });
    try {
      await widget.onSaveUsdaKey(_usdaKey.text.trim());
      if (mounted) _usdaKey.clear();
    } catch (_) {
      if (mounted) {
        _usdaKey.clear();
        setState(
          () => _usdaError = 'Could not save the key. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _usdaBusy = false);
    }
  }

  Future<void> _clearKey() async {
    if (_usdaBusy) return;
    setState(() {
      _usdaBusy = true;
      _usdaError = null;
    });
    try {
      await widget.onClearUsdaKey();
      if (mounted) _usdaKey.clear();
    } catch (_) {
      if (mounted) {
        setState(
          () => _usdaError = 'Could not remove the key. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _usdaBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Food source access',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Text('Manual entries do not need an account or API key.'),
        const SizedBox(height: 12),
        _section(context, [
          Text(
            'Open Food Facts',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (widget.offUsername == null)
            const Text('Sign in to search Open Food Facts.'),
          if (widget.offUsername == null) ...[
            TextField(
              controller: _username,
              enabled: !_offBusy,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Username'),
            ),
            TextField(
              controller: _password,
              enabled: !_offBusy,
              onChanged: (_) => setState(() {}),
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              decoration: const InputDecoration(labelText: 'Password'),
            ),
            TextButton(
              onPressed:
                  _offBusy ||
                      _username.text.trim().isEmpty ||
                      _password.text.isEmpty
                  ? null
                  : _signIn,
              child: const Text('Sign in'),
            ),
          ] else ...[
            Text('Signed in as ${widget.offUsername}'),
            TextButton(
              onPressed: _offBusy ? null : _signOut,
              child: const Text('Sign out'),
            ),
          ],
          if (_offBusy)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          if (_offError != null)
            Text(
              _offError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ]),
        const SizedBox(height: 12),
        _section(context, [
          Text(
            'USDA FoodData Central',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (widget.usdaKeyUncertain)
            const Text('Key status uncertain; remove or replace it.')
          else if (widget.usdaKeySet)
            const Text('Key saved')
          else
            const Text('Add your personal API key to search USDA.'),
          TextField(
            controller: _usdaKey,
            enabled: !_usdaBusy,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'USDA API key'),
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: _usdaBusy || _usdaKey.text.trim().isEmpty
                    ? null
                    : _saveKey,
                child: const Text('Save key'),
              ),
              if (widget.usdaKeySet)
                TextButton(
                  onPressed: _usdaBusy ? null : _clearKey,
                  child: const Text('Remove key'),
                ),
            ],
          ),
          if (_usdaBusy)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          if (_usdaError != null)
            Text(
              _usdaError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ]),
      ],
    );
  }

  Widget _section(BuildContext context, List<Widget> children) => Card(
    color: Theme.of(context).colorScheme.surfaceContainer,
    elevation: 0,
    margin: EdgeInsets.zero,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}
