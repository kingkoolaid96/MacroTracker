import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/data/local_macro_store.dart';
import '../../../core/domain/daily_totals.dart';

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
    this.enabled = true,
    this.canChange,
  });

  final LocalMacroStore store;
  final DateTime date;
  final String? selectedId;
  final ValueChanged<String?> onChanged;
  final ValueChanged<bool>? onBusyChanged;
  final ValueChanged<String?>? onErrorChanged;
  final bool enabled;
  final bool Function()? canChange;

  @override
  State<FoodCategorySelector> createState() => _FoodCategorySelectorState();
}

class _FoodCategorySelectorState extends State<FoodCategorySelector> {
  bool _creating = false;

  Future<void> _createCategory() async {
    if (_creating || !widget.enabled || !(widget.canChange?.call() ?? true)) {
      return;
    }
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _CreateCategoryDialog(),
    );
    if (!mounted || name == null) return;
    final onBusyChanged = widget.onBusyChanged;
    final onErrorChanged = widget.onErrorChanged;
    setState(() => _creating = true);
    onBusyChanged?.call(true);
    onErrorChanged?.call(null);
    try {
      final category = FoodCategory(
        id: const Uuid().v4(),
        date: widget.date,
        name: name,
      );
      await widget.store.addFoodCategory(category);
      if (!mounted) return;
      setState(() {});
      widget.onChanged(category.id);
    } catch (_) {
      if (!mounted) return;
      const message = 'Could not create category. Please try again.';
      if (onErrorChanged != null) {
        onErrorChanged(message);
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) {
        setState(() => _creating = false);
      }
      onBusyChanged?.call(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = widget.store.listFoodCategories(widget.date);
    final selected =
        categories.any((category) => category.id == widget.selectedId)
        ? widget.selectedId
        : null;
    return Row(
      children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            key: const Key('food-category-picker'),
            initialValue: selected,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Category for this day',
            ),
            items: [
              const DropdownMenuItem<String>(
                value: null,
                child: Text('Uncategorized', overflow: TextOverflow.ellipsis),
              ),
              for (final category in categories)
                DropdownMenuItem<String>(
                  value: category.id,
                  child: Text(
                    category.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _creating || !widget.enabled ? null : widget.onChanged,
          ),
        ),
        IconButton(
          key: const Key('food-category-add'),
          tooltip: 'New category',
          onPressed: _creating || !widget.enabled ? null : _createCategory,
          icon: const Icon(Icons.add_circle_outline),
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
    title: const Text('New category for this day'),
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
