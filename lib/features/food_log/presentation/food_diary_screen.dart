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
    this.onChanged,
    this.onFoodDeletePendingChanged,
    this.onFoodDeleteError,
  });

  final LocalMacroStore store;
  final DateTime selectedDate;

  /// May be called after this diary is disposed, including after a partial
  /// category deletion. Owners that use State.setState must check mounted.
  final VoidCallback? onChanged;

  /// Allows the owner to avoid refreshing from Hive's optimistic delete before
  /// its write completes. Called only while this widget remains mounted.
  final ValueChanged<bool>? onFoodDeletePendingChanged;

  /// Called when the owner route is ready to display a delete failure.
  final VoidCallback? onFoodDeleteError;

  @override
  State<FoodDiaryScreen> createState() => _FoodDiaryScreenState();
}

class _FoodDiaryScreenState extends State<FoodDiaryScreen> {
  static final _diaries = Expando<Set<_FoodDiaryScreenState>>();
  late DateTime _selectedDate = _calendarDate(widget.selectedDate);
  bool _deleting = false;
  FoodLogEntry? _pendingDeletedEntry;
  bool _pendingDeleteError = false;
  Animation<double>? _coverAnimation;

  bool get _routeReady {
    final route = ModalRoute.of(context);
    return route == null ||
        (route.isCurrent &&
            (route.secondaryAnimation?.status ?? AnimationStatus.dismissed) ==
                AnimationStatus.dismissed);
  }

  void _showDeleteErrorWhenReady() {
    if (!mounted || !_pendingDeleteError || !_routeReady) return;
    _pendingDeleteError = false;
    final report = widget.onFoodDeleteError;
    if (report != null) {
      report();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not delete food. Please try again.'),
        ),
      );
    }
  }

  void _coverStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) _showDeleteErrorWhenReady();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animation = ModalRoute.of(context)?.secondaryAnimation;
    if (!identical(animation, _coverAnimation)) {
      _coverAnimation?.removeStatusListener(_coverStatusChanged);
      _coverAnimation = animation;
      _coverAnimation?.addStatusListener(_coverStatusChanged);
    }
    if (_pendingDeleteError && _routeReady) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _showDeleteErrorWhenReady(),
      );
    }
  }

  void _register(LocalMacroStore store) =>
      (_diaries[store] ??= <_FoodDiaryScreenState>{}).add(this);

  @override
  void initState() {
    super.initState();
    _register(widget.store);
  }

  @override
  void dispose() {
    _coverAnimation?.removeStatusListener(_coverStatusChanged);
    _diaries[widget.store]?.remove(this);
    super.dispose();
  }

  static DateTime _calendarDate(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  @override
  void didUpdateWidget(covariant FoodDiaryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      _diaries[oldWidget.store]?.remove(this);
      _register(widget.store);
    }
    if (_calendarDate(oldWidget.selectedDate) !=
        _calendarDate(widget.selectedDate)) {
      _selectedDate = _calendarDate(widget.selectedDate);
    }
  }

  List<FoodLogEntry> get _entries {
    final entries = widget.store
        .listFoodEntries()
        .where((entry) => _calendarDate(entry.date) == _selectedDate)
        .toList();
    // Hive can expose the deletion optimistically before the write completes.
    // Keep the pending row consistent with Home's committed totals until the
    // result (including a rollback) is known.
    final pending = _pendingDeletedEntry;
    if (pending != null &&
        _calendarDate(pending.date) == _selectedDate &&
        !entries.any((entry) => entry.id == pending.id)) {
      entries.add(pending);
    }
    return entries;
  }

  List<FoodCategory> get _categories =>
      widget.store.listFoodCategories(_selectedDate);

  List<Widget> _groupedEntries(BuildContext context) {
    final entries = _entries;
    final categories = _categories;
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
          category: category,
        ),
      if (unassigned.isNotEmpty)
        _categoryGroup(context, 'uncategorized', 'Uncategorized', unassigned),
    ];
  }

  Widget _categoryGroup(
    BuildContext context,
    String id,
    String name,
    Iterable<FoodLogEntry> entries, {
    FoodCategory? category,
  }) => Column(
    key: Key('food-category-group-$id'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Row(
          children: [
            Expanded(
              child: Text(name, style: Theme.of(context).textTheme.titleMedium),
            ),
            if (category != null)
              IconButton(
                key: Key('delete-category-$id'),
                tooltip: 'Delete category $name',
                onPressed: _deleting ? null : () => _deleteCategory(category),
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
      ),
      for (final entry in entries) _entryTile(entry),
    ],
  );

  Future<void> _deleteCategory(FoodCategory category) async {
    if (_deleting) return;
    final date = _selectedDate;
    final store = widget.store;
    final onChanged = widget.onChanged;
    final dateLabel = MaterialLocalizations.of(context).formatFullDate(date);
    var saving = false;
    String? error;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) => PopScope(
          canPop: !saving,
          child: AlertDialog(
            title: const Text('Delete category?'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Delete ${category.name} on $dateLabel? Foods will be moved to Uncategorized. No food or nutrition will be deleted.',
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving
                    ? null
                    : () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (saving || _deleting) return;
                        updateDialog(() {
                          saving = true;
                          error = null;
                        });
                        if (mounted) {
                          setState(() => _deleting = true);
                        } else {
                          _deleting = true;
                        }
                        final navigator = Navigator.of(dialogContext);
                        final route = ModalRoute.of(dialogContext);
                        var failed = false;
                        try {
                          await store.deleteFoodCategory(date, category.id);
                        } catch (_) {
                          failed = true;
                        }
                        if (mounted) {
                          setState(() => _deleting = false);
                        } else {
                          _deleting = false;
                        }
                        final notificationErrors = <FlutterErrorDetails>[];
                        void notify(VoidCallback? callback) {
                          if (callback == null) return;
                          try {
                            callback();
                          } catch (error, stack) {
                            notificationErrors.add(
                              FlutterErrorDetails(
                                exception: error,
                                stack: stack,
                                library: 'food diary',
                                context: ErrorDescription(
                                  'notifying a category deletion',
                                ),
                              ),
                            );
                          }
                        }

                        notify(onChanged);
                        // A replacement diary may have loaded while the write
                        // was pending. Refresh all other live views of this store.
                        for (final diary in List<_FoodDiaryScreenState>.of(
                          _diaries[store] ?? const <_FoodDiaryScreenState>{},
                        )) {
                          if (!diary.mounted || identical(diary, this)) {
                            continue;
                          }
                          notify(() {
                            diary.setState(() {});
                            diary.widget.onChanged?.call();
                          });
                        }
                        try {
                          if (dialogContext.mounted) {
                            updateDialog(() {
                              saving = false;
                              error = failed
                                  ? 'Could not delete category. Please try again.'
                                  : null;
                            });
                            if (!failed) {
                              await WidgetsBinding.instance.endOfFrame;
                              if (navigator.mounted &&
                                  route?.isActive == true) {
                                if (route!.isCurrent) {
                                  navigator.pop();
                                } else {
                                  navigator.removeRoute(route);
                                }
                              }
                            }
                          }
                        } finally {
                          for (final details in notificationErrors) {
                            FlutterError.reportError(details);
                          }
                        }
                      },
                child: Text(saving ? 'Deleting…' : 'Delete category'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openForm({required FoodLogEntry entry}) async {
    var categoryId = entry.categoryId;
    var saving = false;
    var categorySaving = false;
    String? saveError;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => PopScope(
          canPop: !saving && !categorySaving,
          child: AlertDialog(
            title: const Text('Edit food'),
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
                    await widget.store.updateFoodEntry(
                      FoodLogEntry(
                        id: submitted.id,
                        date: submitted.date,
                        name: submitted.name,
                        nutrition: submitted.nutrition,
                        categoryId: categoryId,
                      ),
                    );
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
    setState(() {
      _deleting = true;
      _pendingDeletedEntry = entry;
    });
    widget.onFoodDeletePendingChanged?.call(true);
    try {
      await widget.store.deleteFoodEntry(entry.id);
      if (!mounted) return;
      widget.onChanged?.call();
    } catch (_) {
      if (!mounted) return;
      widget.onChanged?.call();
      _pendingDeleteError = true;
      _showDeleteErrorWhenReady();
    } finally {
      if (mounted) {
        setState(() {
          _deleting = false;
          _pendingDeletedEntry = null;
        });
        widget.onFoodDeletePendingChanged?.call(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_deleting,
    child: AbsorbPointer(
      absorbing: _deleting,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ..._groupedEntries(context),
          if (_entries.isEmpty && _categories.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No foods logged for this day.'),
            ),
        ],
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
