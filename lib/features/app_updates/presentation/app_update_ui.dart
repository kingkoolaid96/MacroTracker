import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/solar_tokens.dart';

import '../data/github_update_client.dart' show ReleaseHistoryTooLargeException;

/// A candidate already validated against the update channel by the gateway.
class UpdateCandidate {
  const UpdateCandidate({
    required this.versionCode,
    required this.url,
    required this.sha256,
    required this.sizeBytes,
  });
  final int versionCode;
  final String url;
  final String sha256;
  final int sizeBytes;
}

enum UpdateInstallResult {
  installerStarted,
  permissionRequired,
  readyToInstall,
  downloadInProgress,
}

abstract interface class UpdateGateway {
  Future<UpdateCandidate?> check();
  Future<UpdateInstallResult> install(UpdateCandidate candidate);
  Future<void> openInstallPermissionSettings();
}

class UpdateController extends ChangeNotifier {
  UpdateController(this.gateway);
  final UpdateGateway gateway;
  UpdateCandidate? available;
  bool checking = false;
  bool installing = false;
  bool checked = false;
  bool checkFailed = false;
  bool releaseHistoryTooLarge = false;
  bool installFailed = false;
  bool settingsFailed = false;
  UpdateInstallResult? installResult;
  bool _disposed = false;
  int _settingsGeneration = 0;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> check() async {
    if (checking || installing || _disposed) return;
    _settingsGeneration++;
    checking = true;
    checkFailed = false;
    releaseHistoryTooLarge = false;
    installFailed = false;
    settingsFailed = false;
    installResult = null;
    _changed();
    try {
      final result = await gateway.check();
      if (!_disposed) available = result;
    } on ReleaseHistoryTooLargeException {
      if (!_disposed) {
        available = null;
        releaseHistoryTooLarge = true;
      }
    } catch (_) {
      if (!_disposed) {
        available = null;
        checkFailed = true;
      }
    } finally {
      if (!_disposed) {
        checked = true;
        checking = false;
        _changed();
      }
    }
  }

  Future<void> install() async {
    final candidate = available;
    if (candidate == null || checking || installing || _disposed) return;
    _settingsGeneration++;
    installing = true;
    installFailed = false;
    settingsFailed = false;
    installResult = null;
    _changed();
    try {
      // Every attempt goes through Android again: its cached file may be gone.
      final result = await gateway.install(candidate);
      if (!_disposed) installResult = result;
    } catch (_) {
      if (!_disposed) installFailed = true;
    } finally {
      if (!_disposed) {
        installing = false;
        _changed();
      }
    }
  }

  Future<void> openInstallPermissionSettings() async {
    if (_disposed) return;
    final generation = ++_settingsGeneration;
    settingsFailed = false;
    _changed();
    try {
      await gateway.openInstallPermissionSettings();
    } catch (_) {
      if (!_disposed && generation == _settingsGeneration) {
        settingsFailed = true;
        _changed();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Checks without interrupting startup; a visible badge marks available updates.
class AppUpdateButton extends StatefulWidget {
  const AppUpdateButton({super.key, required this.controller});
  final UpdateController controller;

  @override
  State<AppUpdateButton> createState() => _AppUpdateButtonState();
}

class _AppUpdateButtonState extends State<AppUpdateButton> {
  int? _announcedVersion;

  void _checkIfNeeded() {
    final controller = widget.controller;
    if (!controller.checked && !controller.checking) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(widget.controller, controller)) {
          unawaited(controller.check());
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_announce);
    _checkIfNeeded();
  }

  @override
  void didUpdateWidget(covariant AppUpdateButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_announce);
      widget.controller.addListener(_announce);
      _announcedVersion = null;
      _checkIfNeeded();
    }
  }

  void _open() {
    if (!mounted) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => AppUpdatesScreen(controller: widget.controller),
      ),
    );
  }

  void _announce() {
    final version = widget.controller.available?.versionCode;
    if (!mounted || version == null || version == _announcedVersion) return;
    _announcedVersion = version;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('An app update is available.'),
        action: SnackBarAction(label: 'View', onPressed: _open),
      ),
    );
  }

  @override
  void dispose() {
    widget.controller.removeListener(_announce);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) => IconButton(
      tooltip: 'App updates',
      onPressed: _open,
      icon: Badge(
        key: widget.controller.available == null
            ? null
            : const Key('app-update-available'),
        isLabelVisible: widget.controller.available != null,
        child: const Icon(Icons.system_update_alt),
      ),
    ),
  );
}

class AppUpdatesScreen extends StatefulWidget {
  const AppUpdatesScreen({super.key, required this.controller});
  final UpdateController controller;

  @override
  State<AppUpdatesScreen> createState() => _AppUpdatesScreenState();
}

class _AppUpdatesScreenState extends State<AppUpdatesScreen> {
  void _checkIfNeeded() {
    final controller = widget.controller;
    if (!controller.checked && !controller.checking) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(widget.controller, controller)) {
          unawaited(controller.check());
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _checkIfNeeded();
  }

  @override
  void didUpdateWidget(covariant AppUpdatesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) _checkIfNeeded();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('App updates')),
    body: AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final state = widget.controller;
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              key: const ValueKey('update-status-surface'),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: SolarColors.glassCanopy,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: SolarColors.softHorizon),
              ),
              child: DefaultTextStyle.merge(
                style: const TextStyle(color: SolarColors.moonCream),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (state.checking)
                      const Center(child: CircularProgressIndicator())
                    else if (state.releaseHistoryTooLarge)
                      const Text(
                        'GitHub release history too large for automatic checks; maintainer action is required.',
                      )
                    else if (state.checkFailed)
                      const Text(
                        'Could not check for updates. Please try again.',
                      )
                    else if (state.available == null) ...[
                      if (state.checked) const Text('No newer release found.'),
                    ] else ...[
                      Text(
                        'Update available',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text('Build ${state.available!.versionCode}'),
                      const SizedBox(height: 16),
                      const Text(
                        'Android may ask you to allow installation and confirm the update.',
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: state.installing ? null : state.install,
                        child: Text(
                          state.installing
                              ? 'Downloading update…'
                              : 'Download and install',
                        ),
                      ),
                    ],
                    if (state.installResult ==
                        UpdateInstallResult.permissionRequired) ...[
                      const SizedBox(height: 16),
                      const Text(
                        'Allow installs from this app in Android settings, then return and try again.',
                      ),
                      TextButton(
                        onPressed: state.openInstallPermissionSettings,
                        child: const Text('Open settings'),
                      ),
                    ],
                    if (state.settingsFailed) ...[
                      const SizedBox(height: 16),
                      const Text(
                        'Could not open settings. Open Android settings manually and allow installs from this app, then try again.',
                      ),
                    ],
                    if (state.installResult ==
                        UpdateInstallResult.installerStarted) ...[
                      const SizedBox(height: 16),
                      const Text(
                        'Android installer opened or was requested; complete its prompt. If it did not appear, try again.',
                      ),
                    ],
                    if (state.installResult ==
                        UpdateInstallResult.readyToInstall) ...[
                      const SizedBox(height: 16),
                      const Text(
                        'The update was downloaded, but the installer could not open while the app was in the background. Return to this screen and tap Download and install to try again.',
                      ),
                    ],
                    if (state.installResult ==
                        UpdateInstallResult.downloadInProgress) ...[
                      const SizedBox(height: 16),
                      const Text(
                        'The update is still downloading. Please try again shortly.',
                      ),
                    ],
                    if (state.installFailed) ...[
                      const SizedBox(height: 16),
                      const Text(
                        'Could not prepare or open the update. Check your internet connection and free storage, and make sure an Android installer is available, then try again.',
                      ),
                    ],
                    const SizedBox(height: 16),
                    OutlinedButton(
                      onPressed: state.checking || state.installing
                          ? null
                          : state.check,
                      child: Text(
                        state.releaseHistoryTooLarge
                            ? 'Check after maintainer action'
                            : 'Check again',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
