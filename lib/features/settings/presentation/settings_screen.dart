import 'package:flutter/material.dart';

import '../../app_updates/presentation/app_update_ui.dart';

/// A failed write can still have committed; null means readback also failed.
class AppearanceSaveException implements Exception {
  const AppearanceSaveException(this.cause, this.storedForestDusk);
  final Object cause;
  final bool? storedForestDusk;
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.forestDusk,
    this.appearanceUnknown = false,
    required this.onSaveAppearance,
    this.updateController,
  });

  final bool forestDusk;
  final bool appearanceUnknown;
  final Future<void> Function(bool) onSaveAppearance;
  final UpdateController? updateController;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late bool forestDusk = widget.forestDusk;
  bool saving = false;
  late bool appearanceUnknown = widget.appearanceUnknown;

  Future<void> _select(bool value) async {
    if (saving || appearanceUnknown || value == forestDusk) return;
    setState(() => saving = true);
    try {
      await widget.onSaveAppearance(value);
      if (mounted) setState(() => forestDusk = value);
    } on AppearanceSaveException catch (error) {
      if (mounted) {
        final actual = error.storedForestDusk;
        final changed = actual != null && actual != forestDusk;
        setState(() {
          if (actual == null) {
            appearanceUnknown = true;
          } else {
            forestDusk = actual;
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              actual == null
                  ? 'Could not verify appearance after a save error.'
                  : changed
                  ? 'Appearance save reported an error. Selection reflects the stored value.'
                  : 'Could not save appearance. Please try again.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save appearance. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Appearance', style: Theme.of(context).textTheme.titleLarge),
          RadioGroup<bool>(
            groupValue: forestDusk,
            onChanged: (value) {
              if (value != null) _select(value);
            },
            child: Column(
              children: [
                RadioListTile<bool>(
                  title: const Text('Nighttime Solarpunk'),
                  value: false,
                  enabled: !saving && !appearanceUnknown,
                ),
                RadioListTile<bool>(
                  title: const Text('Forest Dusk'),
                  value: true,
                  enabled: !saving && !appearanceUnknown,
                ),
              ],
            ),
          ),
          if (appearanceUnknown)
            const Text(
              'Appearance could not be verified. Restart the app to reload it.',
            ),
          if (saving) const LinearProgressIndicator(),
          const Divider(),
          if (widget.updateController == null)
            const ListTile(
              title: Text('App updates'),
              subtitle: Text('App updates unavailable on this device.'),
            )
          else
            ListTile(
              title: const Text('App updates'),
              trailing: const Icon(Icons.chevron_right),
              onTap: saving
                  ? null
                  : () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => AppUpdatesScreen(
                          controller: widget.updateController!,
                        ),
                      ),
                    ),
            ),
        ],
      ),
    ),
  );
}
