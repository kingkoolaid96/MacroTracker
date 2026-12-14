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

class _RenameCategoryDialog extends StatefulWidget {
  const _RenameCategoryDialog({
    required this.store,
    required this.date,
    required this.category,
    required this.onFinished,
  });
  final LocalMacroStore store;
  final DateTime date;
  final FoodCategory category;
  final VoidCallback onFinished;
  @override
  State<_RenameCategoryDialog> createState() => _RenameCategoryDialogState();
}

class _RenameCategoryDialogState extends State<_RenameCategoryDialog> {
  late final _name = TextEditingController(text: widget.category.name);
  bool _saving = false;
  String? _error;
  bool _uncertain = false;
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || _uncertain) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a category name');
      return;
    }
    try {
      final categories = widget.store.listFoodCategories(widget.date);
      if (categories.any(
        (c) =>
            c.id != widget.category.id &&
            c.name.trim().toLowerCase() == name.toLowerCase(),
      )) {
        setState(() => _error = 'A category with this name already exists');
        return;
      }
    } catch (_) {
      setState(() {
        _error = 'Could not read categories. Close and retry.';
        _uncertain = true;
      });
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    var failed = false;
    try {
      await widget.store.renameFoodCategory(
        widget.date,
        widget.category.id,
        name,
      );
    } catch (_) {
      failed = true;
    }
    widget.onFinished();
    if (!mounted) return;
    if (!failed) {
      setState(() => _saving = false);
      await WidgetsBinding.instance.endOfFrame;
      if (navigator.mounted && route?.isActive == true) {
        if (route!.isCurrent) {
          navigator.pop();
        } else {
          navigator.removeRoute(route);
        }
      }
      return;
    }
    try {
      final matches = widget.store
          .listFoodCategories(widget.date)
          .where((c) => c.id == widget.category.id)
          .toList();
      if (matches.length != 1) throw StateError('Category unavailable');
      setState(() {
        _saving = false;
        _error = matches.single.name == name
            ? 'The change was saved, but an error occurred. Close to continue.'
            : 'Could not rename category. Please try again.';
        _uncertain = matches.single.name == name;
      });
    } catch (_) {
      setState(() {
        _saving = false;
        _uncertain = true;
        _error = 'Could not verify the category. Close and retry.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: const Text('Rename category'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('rename-category-name'),
              controller: _name,
              enabled: !_saving && !_uncertain,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Category name',
                errorText: _error,
              ),
              onSubmitted: (_) => _save(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving || _uncertain ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save category'),
        ),
      ],
    ),
  );
}

class _FoodDiaryScreenState extends State<FoodDiaryScreen> {
  static final _diaries = Expando<Set<_FoodDiaryScreenState>>();
  late DateTime _selectedDate = _calendarDate(widget.selectedDate);
  bool _deleting = false;
  FoodLogEntry? _pendingDeletedEntry;
  bool _pendingDeleteError = false;
  bool _foodDeleteUncertain = false;
  String? _deleteNotice;
  String? _pendingDeleteNotice;
  LocalMacroStore? _deleteStore;
  int _categoryGeneration = 0;
  bool _categoryLoading = true;
  String? _categoryError;
  List<FoodCategory> _loadedCategories = [];
  List<FoodLogEntry> _lastFoodSnapshot = [];

  Future<void> _initializeCategories() async {
    final generation = ++_categoryGeneration;
    final store = widget.store;
    final day = _selectedDate;
    if (mounted) {
      setState(() {
        _categoryLoading = true;
        _categoryError = null;
        _loadedCategories = [];
      });
    }
    try {
      await store.ensureFoodCategoriesForDay(day);
      final categories = store.listFoodCategories(day);
      store
          .listFoodEntries(); // Verify both sides before allowing category changes.
      if (!mounted || generation != _categoryGeneration) return;
      setState(() {
        _loadedCategories = categories;
        _categoryLoading = false;
      });
    } catch (_) {
      if (!mounted || generation != _categoryGeneration) return;
      setState(() {
        _categoryLoading = false;
        _categoryError = 'Could not load categories. Please try again.';
      });
    }
  }

  void _refreshCategories() {
    try {
      final categories = widget.store.listFoodCategories(_selectedDate);
      widget.store.listFoodEntries();
      _loadedCategories = categories;
    } catch (_) {
      _categoryError = 'Could not load categories. Please try again.';
    }
  }

  Animation<double>? _coverAnimation;

  bool get _routeReady {
    final route = ModalRoute.of(context);
    return route == null ||
        (route.isCurrent &&
            (route.secondaryAnimation?.status ?? AnimationStatus.dismissed) ==
                AnimationStatus.dismissed);
  }

  void _showDeleteErrorWhenReady() {
    if (!mounted || !_routeReady) return;
    final notice = _pendingDeleteNotice;
    if (notice != null) {
      _pendingDeleteNotice = null;
      setState(() => _deleteNotice = notice);
    }
    if (!_pendingDeleteError) return;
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
    if ((_pendingDeleteError || _pendingDeleteNotice != null) && _routeReady) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _showDeleteErrorWhenReady(),
      );
    }
  }

  void _categoryChanged(bool fromSelector) {
    if (!fromSelector || !mounted || _categoryLoading || _deleting) return;
    setState(_refreshCategories);
    widget.onChanged?.call();
  }

  void _register(LocalMacroStore store) {
    (_diaries[store.notificationIdentity] ??= <_FoodDiaryScreenState>{}).add(
      this,
    );
    FoodCategoryChanges.add(store, _categoryChanged);
  }

  @override
  void initState() {
    super.initState();
    _register(widget.store);
    _initializeCategories();
  }

  @override
  void dispose() {
    _coverAnimation?.removeStatusListener(_coverStatusChanged);
    _diaries[widget.store.notificationIdentity]?.remove(this);
    FoodCategoryChanges.remove(widget.store, _categoryChanged);
    super.dispose();
  }

  static DateTime _calendarDate(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  @override
  void didUpdateWidget(covariant FoodDiaryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changedStore = oldWidget.store != widget.store;
    if (changedStore) {
      _diaries[oldWidget.store.notificationIdentity]?.remove(this);
      FoodCategoryChanges.remove(oldWidget.store, _categoryChanged);
      if (!identical(
        oldWidget.store.notificationIdentity,
        widget.store.notificationIdentity,
      )) {
        _lastFoodSnapshot = [];
        _deleting = false;
        _foodDeleteUncertain = false;
        _pendingDeletedEntry = null;
        _deleteStore = null;
        _deleteNotice = null;
        _pendingDeleteNotice = null;
        _pendingDeleteError = false;
      }
      _register(widget.store);
    }
    final changedDay =
        _calendarDate(oldWidget.selectedDate) !=
        _calendarDate(widget.selectedDate);
    if (changedDay) _selectedDate = _calendarDate(widget.selectedDate);
    if (changedStore || changedDay) {
      _initializeCategories();
    } else if (!_categoryLoading && !_deleting) {
      _refreshCategories();
    }
  }

  List<FoodLogEntry> get _entries {
    try {
      _lastFoodSnapshot = widget.store.listFoodEntries();
    } catch (_) {
      // Keep the last verified snapshot while storage is unreadable.
      if (_categoryError == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _categoryError == null) {
            setState(
              () => _categoryError = 'Could not verify food. Please retry.',
            );
          }
        });
      }
    }
    final entries = _lastFoodSnapshot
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

  List<FoodCategory> get _categories => _loadedCategories;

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
                key: Key('rename-category-$id'),
                tooltip: 'Rename category $name',
                onPressed:
                    _deleting ||
                        _foodDeleteUncertain ||
                        _categoryLoading ||
                        _categoryError != null
                    ? null
                    : () => _renameCategory(category),
                icon: const Icon(Icons.edit_outlined),
              ),
            if (category != null)
              IconButton(
                key: Key('delete-category-$id'),
                tooltip: 'Delete category $name',
                onPressed:
                    _deleting ||
                        _foodDeleteUncertain ||
                        _categoryError != null ||
                        _categoryLoading
                    ? null
                    : () => _deleteCategory(category),
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
      ),
      for (final entry in entries) _entryTile(entry),
    ],
  );

  Future<void> _renameCategory(FoodCategory category) async {
    final store = widget.store;
    final date = _selectedDate;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RenameCategoryDialog(
        store: store,
        date: date,
        category: category,
        onFinished: () {
          FoodCategoryChanges.notify(store, fromSelector: false);
          for (final diary in List<_FoodDiaryScreenState>.of(
            _diaries[store.notificationIdentity] ?? const {},
          )) {
            if (!diary.mounted) continue;
            try {
              diary.setState(diary._refreshCategories);
              if (diary._categoryError == null) diary.widget.onChanged?.call();
            } catch (error, stack) {
              FlutterError.reportError(
                FlutterErrorDetails(
                  exception: error,
                  stack: stack,
                  library: 'food diary',
                  context: ErrorDescription('notifying a category rename'),
                ),
              );
            }
          }
        },
      ),
    );
  }

  Future<void> _deleteCategory(FoodCategory category) async {
    if (_deleting) return;
    final date = _selectedDate;
    final store = widget.store;
    final onChanged = widget.onChanged;
    final dateLabel = MaterialLocalizations.of(context).formatFullDate(date);
    var saving = false;
    var lockRetry = false;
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
                onPressed: saving || lockRetry
                    ? null
                    : () async {
                        if (saving || _deleting || lockRetry) return;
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
                        String? failureMessage;
                        var blocked = false;
                        var uncertain = false;
                        List<FoodLogEntry>? before;
                        try {
                          before = store
                              .listFoodEntries()
                              .where(
                                (e) =>
                                    e.categoryId == category.id &&
                                    _calendarDate(e.date) == date,
                              )
                              .toList();
                          await store.deleteFoodCategory(date, category.id);
                        } catch (_) {
                          failed = true;
                          try {
                            if (before == null) throw StateError('No snapshot');
                            final cats = store
                                .listFoodCategories(date)
                                .where((c) => c.id == category.id)
                                .toList();
                            final foods = store.listFoodEntries();
                            if (cats.length > 1) {
                              throw StateError('Cannot verify');
                            }
                            for (final old in before) {
                              final found = foods
                                  .where((f) => f.id == old.id)
                                  .toList();
                              if (found.length != 1 ||
                                  !_sameEditedFood(
                                    found.single,
                                    old,
                                    found.single.categoryId,
                                  ) ||
                                  !_sameServing(
                                    found.single.serving,
                                    old.serving,
                                  )) {
                                throw StateError(
                                  'Cannot verify food preservation',
                                );
                              }
                            }
                            final stillAssigned = foods.any(
                              (e) =>
                                  e.categoryId == category.id &&
                                  _calendarDate(e.date) == date,
                            );
                            if (cats.isEmpty && !stillAssigned) {
                              blocked = true;
                              failureMessage =
                                  'Category was deleted and foods preserved, but an error occurred. Close to continue.';
                            } else if (cats.isNotEmpty &&
                                before.isNotEmpty &&
                                !stillAssigned) {
                              failureMessage =
                                  'Foods were moved to Uncategorized, but the category remains. You can retry.';
                            } else if (cats.isNotEmpty) {
                              failureMessage =
                                  'Could not delete category. Please try again.';
                            } else {
                              throw StateError('Cannot verify');
                            }
                          } catch (_) {
                            blocked = true;
                            uncertain = true;
                            failureMessage =
                                'Could not verify category deletion. Close and retry loading categories.';
                          }
                        }
                        if (mounted) {
                          setState(() {
                            _deleting = false;
                            _refreshCategories();
                            if (uncertain) {
                              _categoryError =
                                  'Could not verify category deletion. Please retry.';
                            }
                          });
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

                        FoodCategoryChanges.notify(store, fromSelector: false);
                        if (!uncertain) notify(onChanged);
                        // A replacement diary may have loaded while the write
                        // was pending. Refresh all other live views of this store.
                        for (final diary in List<_FoodDiaryScreenState>.of(
                          _diaries[store.notificationIdentity] ??
                              const <_FoodDiaryScreenState>{},
                        )) {
                          if (!diary.mounted || identical(diary, this)) {
                            continue;
                          }
                          notify(() {
                            diary.setState(() {
                              diary._refreshCategories();
                              if (uncertain) {
                                diary._categoryError =
                                    'Could not verify category deletion. Please retry.';
                              }
                            });
                            if (!uncertain) diary.widget.onChanged?.call();
                          });
                        }
                        try {
                          if (dialogContext.mounted) {
                            updateDialog(() {
                              saving = false;
                              lockRetry = blocked;
                              error = failed ? failureMessage : null;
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

  bool _sameServing(FoodServingSnapshot? a, FoodServingSnapshot? b) => a == null
      ? b == null
      : b != null &&
            a.amount == b.amount &&
            a.unit == b.unit &&
            a.gramsPerUnit == b.gramsPerUnit &&
            a.sourceLabel == b.sourceLabel;

  bool _sameEditedFood(
    FoodLogEntry current,
    FoodLogEntry expected,
    String? categoryId,
  ) =>
      current.id == expected.id &&
      _calendarDate(current.date) == _calendarDate(expected.date) &&
      current.name == expected.name &&
      current.categoryId == categoryId &&
      current.nutrition.calories == expected.nutrition.calories &&
      current.nutrition.proteinG == expected.nutrition.proteinG &&
      current.nutrition.fatG == expected.nutrition.fatG &&
      current.nutrition.carbsG == expected.nutrition.carbsG &&
      current.nutrition.fiberG == expected.nutrition.fiberG;

  Future<void> _openForm({required FoodLogEntry entry}) async {
    var categoryId = entry.categoryId;
    var saving = false;
    var categorySaving = false;
    var categoryAvailable = false;
    var editLocked = false;
    String? saveError;
    final store = widget.store;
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
                isSaving:
                    saving ||
                    categorySaving ||
                    !categoryAvailable ||
                    editLocked,
                errorText: saveError,
                categorySelector: FoodCategorySelector(
                  store: store,
                  date: entry.date,
                  selectedId: categoryId,
                  enabled: !saving,
                  canChange: () => !saving && !categorySaving,
                  onChanged: (id) => setDialogState(() => categoryId = id),
                  onAvailabilityChanged: (available) {
                    if (context.mounted && categoryAvailable != available) {
                      setDialogState(() => categoryAvailable = available);
                    }
                  },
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
                  if (saving ||
                      categorySaving ||
                      !categoryAvailable ||
                      editLocked) {
                    return;
                  }
                  setDialogState(() {
                    saving = true;
                    saveError = null;
                  });
                  try {
                    await store.updateFoodEntry(
                      FoodLogEntry(
                        id: submitted.id,
                        date: submitted.date,
                        name: submitted.name,
                        nutrition: submitted.nutrition,
                        categoryId: categoryId,
                      ),
                      expected: entry,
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
                    if (mounted &&
                        identical(
                          widget.store.notificationIdentity,
                          store.notificationIdentity,
                        )) {
                      setState(() {});
                      widget.onChanged?.call();
                    }
                  } catch (_) {
                    var status =
                        'Could not verify the food. Close and reopen it before saving.';
                    var locked = true;
                    var verified = false;
                    try {
                      final matches = store
                          .listFoodEntries()
                          .where((f) => f.id == entry.id)
                          .toList();
                      verified = true;
                      if (matches.length == 1) {
                        final current = matches.single;
                        if (!_sameServing(current.serving, entry.serving)) {
                          status =
                              'This food changed. Close and reopen it before saving.';
                        } else if (_sameEditedFood(
                          current,
                          submitted,
                          categoryId,
                        )) {
                          status =
                              'This food was saved, but an error occurred. Close and reopen it.';
                        } else if (_sameEditedFood(
                          current,
                          entry,
                          entry.categoryId,
                        )) {
                          status = 'Could not save food. Please try again.';
                          locked = false;
                        } else {
                          status =
                              'This food changed. Close and reopen it before saving.';
                        }
                      }
                    } catch (_) {
                      /* The result is uncertain; do not retry. */
                    }
                    if (verified &&
                        mounted &&
                        identical(
                          widget.store.notificationIdentity,
                          store.notificationIdentity,
                        )) {
                      setState(() {});
                      widget.onChanged?.call();
                    }
                    if (!context.mounted) return;
                    setDialogState(() {
                      saving = false;
                      editLocked = locked;
                      saveError = status;
                    });
                  }
                },
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted &&
        identical(
          widget.store.notificationIdentity,
          store.notificationIdentity,
        )) {
      try {
        store.listFoodEntries();
        setState(_refreshCategories);
        widget.onChanged?.call();
      } catch (_) {
        setState(() => _categoryError = 'Could not verify food. Please retry.');
      }
    }
  }

  Future<void> _deleteEntry(FoodLogEntry entry) async {
    if (_deleting || _foodDeleteUncertain) return;
    final store = widget.store;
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
    if (confirmed != true ||
        !mounted ||
        !identical(
          widget.store.notificationIdentity,
          store.notificationIdentity,
        )) {
      return;
    }
    setState(() {
      _deleting = true;
      _pendingDeletedEntry = entry;
      _deleteStore = store;
      _deleteNotice = null;
      _pendingDeleteNotice = null;
    });
    widget.onFoodDeletePendingChanged?.call(true);
    var failed = false;
    try {
      // Do not target a missing, changed or ambiguous record.
      final matches = store
          .listFoodEntries()
          .where((e) => e.id == entry.id)
          .toList();
      if (matches.length != 1 ||
          !_sameEditedFood(matches.single, entry, entry.categoryId) ||
          !_sameServing(matches.single.serving, entry.serving)) {
        throw StateError('Food changed or cannot be identified');
      }
      await store.deleteFoodEntry(entry.id, expected: entry);
    } catch (_) {
      failed = true;
    }
    if (!mounted ||
        !identical(
          widget.store.notificationIdentity,
          store.notificationIdentity,
        )) {
      return;
    }
    _reconcileFoodDelete(store, entry, failed);
  }

  void _reconcileFoodDelete(
    LocalMacroStore store,
    FoodLogEntry entry,
    bool failed,
  ) {
    try {
      final matches = store
          .listFoodEntries()
          .where((e) => e.id == entry.id)
          .toList();
      if (matches.length > 1) {
        throw StateError('Food deletion cannot be verified');
      }
      final changed =
          matches.length == 1 &&
          (!_sameEditedFood(matches.single, entry, entry.categoryId) ||
              !_sameServing(matches.single.serving, entry.serving));
      // Home may itself fail to refresh; do not release the pending guard until
      // both the readback and its owner notification have succeeded.
      widget.onChanged?.call();
      final deleted = matches.isEmpty;
      final clearReadError =
          _categoryError == 'Could not verify food. Please retry.';
      if (clearReadError) store.listFoodCategories(_selectedDate);
      widget.onFoodDeletePendingChanged?.call(false);
      setState(() {
        _deleting = false;
        _foodDeleteUncertain = false;
        _pendingDeletedEntry = null;
        _deleteStore = null;
        if (clearReadError) _categoryError = null;
        _deleteNotice = null;
        if (changed) {
          _pendingDeleteNotice =
              'Food differs from the confirmed entry. Review it before deleting.';
        } else if (failed && deleted) {
          _pendingDeleteNotice = 'Food was deleted, but an error occurred.';
        } else if (failed || !deleted) {
          _pendingDeleteError = true;
        }
      });
    } catch (_) {
      setState(() {
        _deleting = false;
        _foodDeleteUncertain = true;
        _pendingDeleteNotice =
            'Could not verify food deletion. Retry verification before making changes.';
      });
    }
    _showDeleteErrorWhenReady();
  }

  void _retryFoodDeleteVerification() {
    final store = _deleteStore;
    final entry = _pendingDeletedEntry;
    if (!_foodDeleteUncertain ||
        store == null ||
        entry == null ||
        !identical(
          widget.store.notificationIdentity,
          store.notificationIdentity,
        )) {
      return;
    }
    _reconcileFoodDelete(store, entry, true);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_deleting,
    child: AbsorbPointer(
      absorbing: _deleting,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_deleteNotice != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(_deleteNotice!),
                  if (_foodDeleteUncertain)
                    TextButton(
                      onPressed: _retryFoodDeleteVerification,
                      child: const Text('Retry verification'),
                    ),
                  if (!_foodDeleteUncertain)
                    TextButton(
                      onPressed: () => setState(() => _deleteNotice = null),
                      child: const Text('Dismiss'),
                    ),
                ],
              ),
            ),
          if (_categoryLoading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Loading categories…'),
            ),
          if (_categoryError != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(_categoryError!),
                  TextButton(
                    onPressed: _initializeCategories,
                    child: const Text('Retry categories'),
                  ),
                ],
              ),
            ),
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
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    entry.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
              IconButton(
                key: Key('edit-food-${entry.id}'),
                tooltip: 'Edit ${entry.name}',
                onPressed: _categoryError != null || _foodDeleteUncertain
                    ? null
                    : () => _openForm(entry: entry),
                icon: const Icon(Icons.edit_outlined),
              ),
              IconButton(
                key: Key('delete-food-${entry.id}'),
                tooltip: 'Delete ${entry.name}',
                onPressed: _categoryError != null || _foodDeleteUncertain
                    ? null
                    : () => _deleteEntry(entry),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          LayoutBuilder(
            builder: (context, constraints) => Wrap(
              spacing: 12,
              runSpacing: 2,
              children: [
                for (final segment in _nutritionSummary(entry.nutrition))
                  _nutritionSegment(context, segment, constraints.maxWidth),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _nutritionSegment(BuildContext context, String segment, double width) {
    final style = DefaultTextStyle.of(
      context,
    ).style.merge(Theme.of(context).textTheme.bodyMedium);
    final painter = TextPainter(
      text: TextSpan(text: segment, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final fits = painter.width <= width;
    painter.dispose();
    // Keep the value and unit together when wrapping is necessary. Flutter can
    // still break an exceptionally long number if it exceeds the available
    // width, rather than clipping it or reducing the user's text size.
    final lastSpace = segment.lastIndexOf(' ');
    final displayed = fits
        ? segment
        : '${segment.substring(0, lastSpace)}\u00a0${segment.substring(lastSpace + 1)}';
    return Text(
      displayed,
      style: Theme.of(context).textTheme.bodyMedium,
      semanticsLabel: segment,
    );
  }

  List<String> _nutritionSummary(NutritionValues nutrition) {
    final values = <String>[];
    void add(String label, double? value, String unit) {
      if (value != null) values.add('$label ${_number(value)}$unit');
    }

    add('Calories', nutrition.calories, ' kcal');
    add('Protein', nutrition.proteinG, ' g');
    add('Fat', nutrition.fatG, ' g');
    add('Carbs', nutrition.carbsG, ' g');
    add('Fiber', nutrition.fiberG, ' g');
    return values;
  }

  String _number(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toString();
}
