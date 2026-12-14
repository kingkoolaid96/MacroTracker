import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/solar_tokens.dart';
import '../../../core/format/numeric_policy.dart';

import '../data/weight_entry_store.dart';
import '../domain/weight_entry.dart';
import 'weight_entry_form.dart';
import 'weight_history_chart.dart';

/// User-facing weight history, backed by an initialized [WeightEntryStore].
///
/// The app shell can initialize Hive and provide [WeightEntryStore.open], or
/// inject a store constructed with an already-open, dedicated Hive box.
class WeightHistoryScreen extends StatefulWidget {
  const WeightHistoryScreen({super.key, required this.store});

  final WeightEntryStore store;

  @override
  State<WeightHistoryScreen> createState() => _WeightHistoryScreenState();
}

class _WeightHistoryScreenState extends State<WeightHistoryScreen> {
  List<WeightEntry>? _entries;
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    scheduleMicrotask(_loadEntries);
  }

  void _loadEntries() {
    try {
      final entries = widget.store.listEntries();
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loadError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadError = error);
    }
  }

  void _retryLoad() {
    setState(() => _loadError = null);
    scheduleMicrotask(_loadEntries);
  }

  Future<void> _showEntryForm({WeightEntry? existing}) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(existing == null ? 'Add weight' : 'Edit weight'),
        content: SingleChildScrollView(
          child: WeightEntryForm(
            initialEntry: existing,
            onSaved: (entry) {
              Navigator.of(dialogContext).pop();
              unawaited(_saveEntry(entry, previous: existing));
            },
          ),
        ),
      ),
    );
  }

  Future<void> _saveEntry(WeightEntry entry, {WeightEntry? previous}) async {
    try {
      if (previous != null && !_sameDay(previous.date, entry.date)) {
        await widget.store.deleteEntry(previous.date);
      }
      final saving = widget.store.saveEntry(entry);
      if (mounted) _loadEntries();
      await saving;
      if (mounted) _loadEntries();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save weight: $error')),
        );
      }
    }
  }

  Future<void> _confirmDelete(WeightEntry entry) async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete weight entry?'),
        content: const Text('This weight measurement will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (shouldDelete != true) return;
    try {
      await widget.store.deleteEntry(entry.date);
      if (mounted) _loadEntries();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete weight: $error')),
        );
      }
    }
  }

  static bool _sameDay(DateTime first, DateTime second) =>
      first.year == second.year &&
      first.month == second.month &&
      first.day == second.day;

  static String _dateLabel(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Weight history')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _showEntryForm(),
      tooltip: 'Add weight',
      icon: const Icon(Icons.add),
      label: const Text('Add weight'),
    ),
    body: _entries == null
        ? _loadError == null
              ? const Center(child: CircularProgressIndicator())
              : Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Could not load weight history.'),
                      TextButton(
                        onPressed: _retryLoad,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
        : _buildHistory(_entries!),
  );

  Widget _buildHistory(List<WeightEntry> entries) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
    children: [
      WeightHistoryChart(
        label: 'Weight trend',
        unit: 'kg (converted from entered units)',
        points: entries.map((entry) => entry.toChartPoint()).toList(),
      ),
      const SizedBox(height: 24),
      if (entries.isEmpty)
        const Center(
          child: Text('No weight entries yet. Add your first weigh-in.'),
        )
      else ...[
        Text('Entries', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final entry in [...entries].reversed)
          Card(
            key: ValueKey('weight-entry-${_dateLabel(entry.date)}'),
            color: SolarPalette.of(context).card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: SolarPalette.of(context).border),
            ),
            child: ListTile(
              title: Text(
                '${formatTwoDecimals(entry.value)} ${entry.unit.abbreviation}',
              ),
              subtitle: Text(_dateLabel(entry.date)),
              leading: Icon(
                Icons.monitor_weight_outlined,
                color: SolarPalette.of(context).lime,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Edit weight',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _showEntryForm(existing: entry),
                  ),
                  IconButton(
                    tooltip: 'Delete weight',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _confirmDelete(entry),
                  ),
                ],
              ),
            ),
          ),
      ],
    ],
  );
}
