import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/data/local_macro_store.dart';
import '../../../core/domain/daily_totals.dart';

/// Box-scoped presentation notifications, sent only after writes finish.
class FoodCategoryChanges {
  static final _listeners = Expando<Set<void Function(bool)>>();
  static void add(LocalMacroStore store, void Function(bool) listener) =>
      (_listeners[store.notificationIdentity] ??= <void Function(bool)>{}).add(
        listener,
      );
  static void remove(LocalMacroStore store, void Function(bool) listener) =>
      _listeners[store.notificationIdentity]?.remove(listener);
  static void notify(LocalMacroStore store, {required bool fromSelector}) {
    for (final listener in List<void Function(bool)>.of(
      _listeners[store.notificationIdentity] ?? const {},
    )) {
      try {
        listener(fromSelector);
      } catch (error, stack) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'food categories',
          ),
        );
      }
    }
  }
}

/// Chooses or creates a category for one specific calendar day.
class FoodCategorySelector extends StatefulWidget {
  const FoodCategorySelector({
    super.key,
    required this.store,
    required this.date,
    required this.selectedId,
    required this.onChanged,
    this.onBusyChanged,
    this.onErrorChanged,
    this.onAvailabilityChanged,
    this.enabled = true,
    this.canChange,
  });

  final LocalMacroStore store;
  final DateTime date;
  final String? selectedId;
  final ValueChanged<String?> onChanged;
  final ValueChanged<bool>? onBusyChanged;
  final ValueChanged<String?>? onErrorChanged;

  /// True only when category data is verified and selection is safe to save.
  /// Disable submission, not back navigation, when false.
  final ValueChanged<bool>? onAvailabilityChanged;
  final bool enabled;
  final bool Function()? canChange;

  @override
  State<FoodCategorySelector> createState() => _FoodCategorySelectorState();
}

class _FoodCategorySelectorState extends State<FoodCategorySelector> {
  bool _creating = false;
  bool _loading = true;
  String? _loadError;
  int _generation = 0;
  List<FoodCategory> _categories = [];
  bool _verifying = false;

  bool get _reorderBlocked =>
      widget.store.categoryReorderStatus.value != CategoryReorderStatus.idle;

  @override
  void initState() {
    super.initState();
    FoodCategoryChanges.add(widget.store, _categoryChanged);
    widget.store.categoryReorderStatus.addListener(_reorderChanged);
    _initialize();
  }

  @override
  void didUpdateWidget(covariant FoodCategorySelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.categoryReorderStatus.removeListener(_reorderChanged);
      widget.store.categoryReorderStatus.addListener(_reorderChanged);
      _verifying = false;
      FoodCategoryChanges.remove(oldWidget.store, _categoryChanged);
      FoodCategoryChanges.add(widget.store, _categoryChanged);
    }
    if (oldWidget.store != widget.store ||
        DateUtils.dateOnly(oldWidget.date) != DateUtils.dateOnly(widget.date)) {
      _initialize();
    }
  }

  @override
  void dispose() {
    widget.store.categoryReorderStatus.removeListener(_reorderChanged);
    FoodCategoryChanges.remove(widget.store, _categoryChanged);
    super.dispose();
  }

  void _availability(bool available) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.onAvailabilityChanged?.call(
          available &&
              !_loading &&
              _loadError == null &&
              !_creating &&
              !_reorderBlocked,
        );
      }
    });
  }

  void _reorderChanged() {
    if (!mounted) return;
    if (_reorderBlocked) {
      ++_generation;
      setState(() => _loading = false);
      _availability(false);
    } else {
      _initialize();
    }
  }

  Future<void> _verifyReorder() async {
    if (_verifying ||
        widget.store.categoryReorderStatus.value !=
            CategoryReorderStatus.uncertain) {
      return;
    }
    final store = widget.store;
    setState(() => _verifying = true);
    try {
      await store.verifyFoodCategoryReorder();
    } catch (_) {
      // Remain blocked; the same verification can safely be retried.
    } finally {
      if (mounted && identical(store, widget.store)) {
        setState(() => _verifying = false);
      }
    }
  }

  void _categoryChanged(bool fromSelector) {
    if (!mounted || _loading || _creating || _reorderBlocked) return;
    try {
      final categories = widget.store.listFoodCategories(widget.date);
      final missing =
          widget.selectedId != null &&
          !categories.any((c) => c.id == widget.selectedId);
      setState(() => _categories = categories);
      if (missing) widget.onChanged(null);
    } catch (_) {
      setState(() => _loadError = 'Could not verify categories.');
      _availability(false);
    }
  }

  Future<void> _initialize() async {
    final generation = ++_generation;
    if (_reorderBlocked) {
      setState(() {
        _loading = false;
        _loadError = null;
      });
      _availability(false);
      return;
    }
    final store = widget.store;
    final date = widget.date;
    setState(() {
      _loading = true;
      _loadError = null;
      _categories = [];
    });
    _availability(false);
    try {
      await store.ensureFoodCategoriesForDay(date);
      final categories = store.listFoodCategories(date);
      if (!mounted || generation != _generation || _reorderBlocked) return;
      setState(() {
        _categories = categories;
        _loading = false;
      });
      if (widget.selectedId != null &&
          !categories.any((c) => c.id == widget.selectedId)) {
        widget.onChanged(null);
      }
      _availability(true);
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _loadError = 'Could not load categories.';
      });
    }
  }

  Future<void> _createCategory() async {
    if (_reorderBlocked ||
        _creating ||
        _loading ||
        _loadError != null ||
        !widget.enabled ||
        !(widget.canChange?.call() ?? true)) {
      return;
    }
    final generation = _generation;
    final store = widget.store;
    final date = widget.date;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _CreateCategoryDialog(),
    );
    if (!mounted || name == null) return;
    if (generation != _generation ||
        _reorderBlocked ||
        !widget.enabled ||
        !(widget.canChange?.call() ?? true)) {
      const message =
          'Category was not created. Please try again when categories are available.';
      if (widget.onErrorChanged != null) {
        widget.onErrorChanged!(message);
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text(message)));
      }
      return;
    }
    if (_categories.any(
      (c) => c.name.trim().toLowerCase() == name.toLowerCase(),
    )) {
      const message = 'A category with this name already exists.';
      if (widget.onErrorChanged != null) {
        widget.onErrorChanged!(message);
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text(message)));
      }
      return;
    }
    final onBusyChanged = widget.onBusyChanged;
    final onErrorChanged = widget.onErrorChanged;
    final category = FoodCategory(
      id: const Uuid().v4(),
      date: date,
      name: name,
    );
    setState(() => _creating = true);
    _availability(false);
    onBusyChanged?.call(true);
    onErrorChanged?.call(null);
    var failed = false;
    try {
      await store.addFoodCategory(category);
    } catch (_) {
      failed = true;
    }
    try {
      if (generation != _generation || _reorderBlocked) {
        if (mounted &&
            identical(store, widget.store) &&
            DateUtils.isSameDay(date, widget.date)) {
          const message =
              "Category creation finished while category order changed. Check categories before retrying.";
          if (onErrorChanged != null) {
            onErrorChanged(message);
          } else {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text(message)));
          }
        }
        return;
      }
      final categories = store.listFoodCategories(date);
      final committed = categories.any((c) => c.id == category.id);
      if (mounted && generation == _generation) {
        setState(() => _categories = categories);
        if (!failed || committed) widget.onChanged(category.id);
        if (failed) {
          final message = committed
              ? 'Category was created, but an error occurred.'
              : 'Could not create category. Please try again.';
          if (onErrorChanged != null) {
            onErrorChanged(message);
          } else {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(message)));
          }
        }
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _loadError = 'Could not verify categories.');
        onErrorChanged?.call(
          'Could not verify category creation. Retry loading categories.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _creating = false);
        _availability(_loadError == null);
      }
      onBusyChanged?.call(false);
      FoodCategoryChanges.notify(store, fromSelector: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = _categories;
    final selected =
        categories.any((category) => category.id == widget.selectedId)
        ? widget.selectedId
        : null;
    final accessibleLayout = MediaQuery.textScalerOf(context).scale(1) >= 1.3;
    final picker = DropdownButtonFormField<String>(
      key: const Key('food-category-picker'),
      initialValue: selected,
      isExpanded: true,
      isDense: !accessibleLayout,
      itemHeight: accessibleLayout ? null : kMinInteractiveDimension,
      decoration: InputDecoration(
        labelText: accessibleLayout ? null : 'Category for this day',
      ),
      items: [
        DropdownMenuItem<String>(
          value: null,
          child: Text(
            'Uncategorized',
            overflow: accessibleLayout ? null : TextOverflow.ellipsis,
          ),
        ),
        for (final category in categories)
          DropdownMenuItem<String>(
            value: category.id,
            child: Text(
              category.name,
              maxLines: accessibleLayout ? null : 1,
              overflow: accessibleLayout ? null : TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged:
          _reorderBlocked ||
              _creating ||
              _loading ||
              _loadError != null ||
              !widget.enabled
          ? null
          : widget.onChanged,
    );
    final add = IconButton(
      key: const Key('food-category-add'),
      tooltip: 'New category',
      onPressed:
          _reorderBlocked ||
              _creating ||
              _loading ||
              _loadError != null ||
              !widget.enabled
          ? null
          : _createCategory,
      icon: const Icon(Icons.add_circle_outline),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (accessibleLayout) ...[
          Text(
            'Category for this day',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 8),
          Semantics(label: 'Category for this day', child: picker),
          Align(alignment: Alignment.centerLeft, child: add),
        ] else
          Row(
            children: [
              Expanded(child: picker),
              add,
            ],
          ),
        if (_reorderBlocked)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                widget.store.categoryReorderStatus.value ==
                        CategoryReorderStatus.pending
                    ? 'Category order is being saved.'
                    : 'Could not verify category order.',
              ),
              if (widget.store.categoryReorderStatus.value ==
                  CategoryReorderStatus.uncertain)
                TextButton(
                  onPressed: _verifying ? null : _verifyReorder,
                  child: const Text('Retry verification'),
                ),
            ],
          ),
        if (_loadError != null && !_reorderBlocked)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(_loadError!),
              TextButton(
                onPressed: _initialize,
                child: const Text('Retry categories'),
              ),
            ],
          ),
      ],
    );
  }
}

class _CreateCategoryDialog extends StatefulWidget {
  const _CreateCategoryDialog();

  @override
  State<_CreateCategoryDialog> createState() => _CreateCategoryDialogState();
}

class _CreateCategoryDialogState extends State<_CreateCategoryDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _create() {
    if (_formKey.currentState!.validate()) {
      Navigator.of(context).pop(_name.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('New category'),
    content: Form(
      key: _formKey,
      child: TextFormField(
        key: const Key('food-category-name'),
        controller: _name,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(labelText: 'Category name'),
        validator: (value) => value == null || value.trim().isEmpty
            ? 'Enter a category name'
            : null,
        onFieldSubmitted: (_) => _create(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _create, child: const Text('Create category')),
    ],
  );
}
