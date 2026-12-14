import 'package:flutter/material.dart';

import '../../../core/data/local_macro_store.dart';
import '../../../core/domain/daily_totals.dart';
import 'food_category_selector.dart';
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
  bool _deleting = false;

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

  List<FoodCategory> get _categories =>
      widget.store.listFoodCategories(_selectedDate);

  List<Widget> _groupedEntries(BuildContext context) {
    final entries = _entries;
    final categories = _categories;
    if (categories.isEmpty) return entries.map(_entryTile).toList();
    final ids = categories.map((category) => category.id).toSet();
    final unassigned = entries.where(
      (entry) => !ids.contains(entry.categoryId),
    );
    return [
      for (final category in categories)
        _categoryGroup(
          context,
          category.id,
          category.name,
          entries.where((entry) => entry.categoryId == category.id),
        ),
      if (unassigned.isNotEmpty)
        _categoryGroup(context, 'uncategorized', 'Uncategorized', unassigned),
    ];
  }

  Widget _categoryGroup(
    BuildContext context,
    String id,
    String name,
    Iterable<FoodLogEntry> entries,
  ) => Column(
    key: Key('food-category-group-$id'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(name, style: Theme.of(context).textTheme.titleMedium),
      ),
      for (final entry in entries) _entryTile(entry),
    ],
  );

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
    var categoryId = entry?.categoryId;
    var saving = false;
    var categorySaving = false;
    String? saveError;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => PopScope(
          canPop: !saving && !categorySaving,
          child: AlertDialog(
            title: Text(entry == null ? 'Add food' : 'Edit food'),
            content: SizedBox(
              width: 440,
              height:
                  (MediaQuery.sizeOf(context).height -
                          MediaQuery.viewInsetsOf(context).bottom -
                          180)
                      .clamp(80.0, 500.0),
              child: ManualFoodLogForm(
                initialEntry: entry,
                isSaving: saving || categorySaving,
                errorText: saveError,
                categorySelector: FoodCategorySelector(
                  store: widget.store,
                  date: _selectedDate,
                  selectedId: categoryId,
                  enabled: !saving,
                  canChange: () => !saving && !categorySaving,
                  onChanged: (id) => setDialogState(() => categoryId = id),
                  onBusyChanged: (busy) {
                    if (context.mounted) {
                      setDialogState(() => categorySaving = busy);
                    }
                  },
                  onErrorChanged: (message) {
                    if (context.mounted) {
                      setDialogState(() => saveError = message);
                    }
                  },
                ),
                onSubmit: (submitted) async {
                  if (saving || categorySaving) return;
                  setDialogState(() {
                    saving = true;
                    saveError = null;
                  });
                  try {
                    if (entry == null) {
                      await widget.store.addFoodEntry(
                        FoodLogEntry(
                          id: submitted.id,
                          date: _selectedDate,
                          name: submitted.name,
                          nutrition: submitted.nutrition,
                          categoryId: categoryId,
                        ),
                      );
                    } else {
                      await widget.store.updateFoodEntry(
                        FoodLogEntry(
                          id: submitted.id,
                          date: submitted.date,
                          name: submitted.name,
                          nutrition: submitted.nutrition,
                          categoryId: categoryId,
                        ),
                      );
                    }
                    if (!context.mounted) return;
                    setDialogState(() => saving = false);
                    await WidgetsBinding.instance.endOfFrame;
                    if (!context.mounted) return;
                    final navigator = Navigator.of(dialogContext);
                    final route = ModalRoute.of(dialogContext);
                    if (route?.isCurrent == true) {
                      navigator.pop();
                    } else if (route != null) {
                      navigator.removeRoute(route);
                    }
                    setState(() {});
                    widget.onChanged?.call();
                  } catch (_) {
                    if (!context.mounted) return;
                    setDialogState(() {
                      saving = false;
                      saveError = 'Could not save food. Please try again.';
                    });
                  }
                },
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted) {
      setState(() {});
      widget.onChanged?.call();
    }
  }

  Future<void> _deleteEntry(FoodLogEntry entry) async {
    if (_deleting) return;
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
    setState(() => _deleting = true);
    try {
      await widget.store.deleteFoodEntry(entry.id);
      if (!mounted) return;
      widget.onChanged?.call();
    } catch (_) {
      if (!mounted) return;
      widget.onChanged?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not delete food. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_deleting,
    child: AbsorbPointer(
      absorbing: _deleting,
      child: widget.embedded
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ..._groupedEntries(context),
                if (_entries.isEmpty && _categories.isEmpty)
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
                          DateTime(
                            _selectedDate.year,
                            _selectedDate.month,
                            _selectedDate.day - 1,
                          ),
                        ),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Expanded(
                        child: Text(
                          MaterialLocalizations.of(
                            context,
                          ).formatMediumDate(_selectedDate),
                          key: const Key('diary-selected-date'),
                          style: Theme.of(context).textTheme.titleMedium,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Next day',
                        onPressed: () => _changeDate(
                          DateTime(
                            _selectedDate.year,
                            _selectedDate.month,
                            _selectedDate.day + 1,
                          ),
                        ),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                  Expanded(
                    child: _entries.isEmpty && _categories.isEmpty
                        ? const Center(
                            child: Text('No foods logged for this day.'),
                          )
                        : ListView(
                            padding: const EdgeInsets.only(bottom: 88),
                            children: _groupedEntries(context),
                          ),
                  ),
                ],
              ),
            ),
    ),
  );

  Widget _entryTile(FoodLogEntry entry) => Card(
    color: Theme.of(context).colorScheme.surfaceContainer,
    elevation: 0,
    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    clipBehavior: Clip.antiAlias,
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
