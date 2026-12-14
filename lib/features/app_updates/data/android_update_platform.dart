import 'package:flutter/services.dart';

import '../presentation/app_update_ui.dart';

/// Thin bridge; the Android implementation independently validates every input.
class AndroidUpdatePlatform {
  const AndroidUpdatePlatform({
    this.channel = const MethodChannel('org.macrotracker/update'),
  });
  final MethodChannel channel;

  Future<int> installedVersionCode() async {
    final version = await channel.invokeMethod<int>('getInstalledVersionCode');
    if (version == null || version <= 0) {
      throw StateError('Invalid installed version');
    }
    return version;
  }

  Future<UpdateInstallResult> install(UpdateCandidate candidate) async {
    final result = await channel.invokeMapMethod<String, dynamic>(
      'downloadAndInstall',
      <String, Object>{
        'url': candidate.url,
        'sha256': candidate.sha256,
        'sizeBytes': candidate.sizeBytes,
        'versionCode': candidate.versionCode,
      },
    );
    return switch (result?['status']) {
      'installer_started' => UpdateInstallResult.installerStarted,
      'permission_required' => UpdateInstallResult.permissionRequired,
      'ready_to_install' => UpdateInstallResult.readyToInstall,
      'download_in_progress' => UpdateInstallResult.downloadInProgress,
      _ => throw StateError('Unexpected installer result'),
    };
  }

  Future<void> openInstallPermissionSettings() =>
      channel.invokeMethod<void>('openInstallPermissionSettings');
}
