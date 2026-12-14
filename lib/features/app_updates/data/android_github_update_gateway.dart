import '../presentation/app_update_ui.dart';
import 'android_update_platform.dart';
import 'github_update_client.dart';

/// Bridges the GitHub channel to the native Android installer.
class AndroidGithubUpdateGateway implements UpdateGateway {
  AndroidGithubUpdateGateway({
    required this.client,
    this.platform = const AndroidUpdatePlatform(),
  });
  final GithubUpdateClient client;
  final AndroidUpdatePlatform platform;

  @override
  Future<UpdateCandidate?> check() async {
    final versionCode = await platform.installedVersionCode();
    final update = await client.check(installedVersionCode: versionCode);
    if (update == null) return null;
    return UpdateCandidate(
      versionCode: update.versionCode,
      url: update.downloadUrl.toString(),
      sha256: update.sha256,
      sizeBytes: update.sizeBytes,
    );
  }

  @override
  Future<UpdateInstallResult> install(UpdateCandidate candidate) =>
      platform.install(candidate);

  @override
  Future<void> openInstallPermissionSettings() =>
      platform.openInstallPermissionSettings();
}
