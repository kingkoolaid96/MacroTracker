import 'package:flutter/material.dart';

import '../../../core/data/local_macro_store.dart';
import '../../../core/domain/daily_totals.dart';
import 'manual_food_log_form.dart';

/// Dated local food log with manual add, edit, and confirmed delete actions.
class FoodDiaryScreen extends StatefulWidget {
  const FoodDiaryScreen({
    super.key,
    required this.store,
    required this.selectedDate,
    this.onDateChanged,
    this.onChanged,
    this.embedded = false,
  });

  final LocalMacroStore store;
  final DateTime selectedDate;
  final ValueChanged<DateTime>? onDateChanged;
  final VoidCallback? onChanged;
  final bool embedded;

  @override
  State<FoodDiaryScreen> createState() => _FoodDiaryScreenState();
}

class _FoodDiaryScreenState extends State<FoodDiaryScreen> {
  late DateTime _selectedDate = _calendarDate(widget.selectedDate);

  static DateTime _calendarDate(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  @override
  void didUpdateWidget(covariant FoodDiaryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_calendarDate(oldWidget.selectedDate) !=
        _calendarDate(widget.selectedDate)) {
      _selectedDate = _calendarDate(widget.selectedDate);
    }
  }

  List<FoodLogEntry> get _entries => widget.store
      .listFoodEntries()
      .where((entry) => _calendarDate(entry.date) == _selectedDate)
      .toList(growable: false);

  Future<void> _selectDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (date != null) _changeDate(date);
  }

  void _changeDate(DateTime date) {
    setState(() => _selectedDate = _calendarDate(date));
    widget.onDateChanged?.call(_selectedDate);
  }

  Future<void> _openForm({FoodLogEntry? entry}) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(entry == null ? 'Add food' : 'Edit food'),
        content: SizedBox(
          width: 440,
          height: 500,
          child: ManualFoodLogForm(
            initialEntry: entry,
            onSubmit: (submitted) {
              try {
                if (entry == null) {
                  widget.store.addFoodEntry(
                    FoodLogEntry(
                      id: submitted.id,
                      date: _selectedDate,
                      name: submitted.name,
                      nutrition: submitted.nutrition,
                    ),
                  );
                } else {
                  widget.store.updateFoodEntry(submitted);
                }
                Navigator.of(dialogContext).pop();
                setState(() {});
                widget.onChanged?.call();
              } catch (error) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Could not save food: $error')),
                );
              }
            },
          ),
        ),
      ),
    );
  }

  Future<void> _deleteEntry(FoodLogEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete food?'),
        content: Text('Delete ${entry.name} from this day?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    widget.store.deleteFoodEntry(entry.id);
    setState(() {});
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) => widget.embedded
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final entry in _entries) _entryTile(entry),
            if (_entries.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No foods logged for this day.'),
              ),
          ],
        )
      : Scaffold(
          appBar: AppBar(
            title: const Text('Food diary'),
            actions: [
              IconButton(
                key: const Key('diary-date-picker'),
                tooltip: 'Select date',
                onPressed: _selectDate,
                icon: const Icon(Icons.calendar_today),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            key: const Key('diary-add-food'),
            onPressed: () => _openForm(),
            icon: const Icon(Icons.add),
            label: const Text('Add food'),
          ),
          body: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Previous day',
                    onPressed: () => _changeDate(
                      _selectedDate.subtract(const Duration(days: 1)),
                    ),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text(
                    MaterialLocalizations.of(
                      context,
                    ).formatMediumDate(_selectedDate),
                    key: const Key('diary-selected-date'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  IconButton(
                    tooltip: 'Next day',
                    onPressed: () =>
                        _changeDate(_selectedDate.add(const Duration(days: 1))),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              Expanded(
                child: _entries.isEmpty
                    ? const Center(child: Text('No foods logged for this day.'))
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 88),
                        itemCount: _entries.length,
                        itemBuilder: (context, index) =>
                            _entryTile(_entries[index]),
                      ),
              ),
            ],
          ),
        );

  Widget _entryTile(FoodLogEntry entry) => Card(
    child: ListTile(
      title: Text(entry.name),
      subtitle: Text(_nutritionSummary(entry.nutrition)),
      isThreeLine: true,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: Key('edit-food-${entry.id}'),
            tooltip: 'Edit ${entry.name}',
            onPressed: () => _openForm(entry: entry),
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            key: Key('delete-food-${entry.id}'),
            tooltip: 'Delete ${entry.name}',
            onPressed: () => _deleteEntry(entry),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
    ),
  );

  String _nutritionSummary(NutritionValues nutrition) {
    final values = <String>[];
    void add(String label, double? value, String unit) {
      if (value != null) values.add('$label ${_number(value)}$unit');
    }

    add('Calories', nutrition.calories, ' kcal');
    add('Protein', nutrition.proteinG, ' g');
    add('Fat', nutrition.fatG, ' g');
    add('Carbs', nutrition.carbsG, ' g');
    add('Fiber', nutrition.fiberG, ' g');
    return values.join(' · ');
  }

  String _number(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toString();
}
