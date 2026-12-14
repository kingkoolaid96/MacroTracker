import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/domain/daily_totals.dart';

/// Reusable form for logging one food portion without persistence concerns.
class ManualFoodLogForm extends StatefulWidget {
  const ManualFoodLogForm({
    super.key,
    required this.onSubmit,
    this.initialEntry,
    this.categorySelector,
    this.header,
    this.onDraftChanged,
    this.isSaving = false,
    this.errorText,
  });

  final ValueChanged<FoodLogEntry> onSubmit;
  final FoodLogEntry? initialEntry;
  final Widget? categorySelector;
  final Widget? header;
  final ValueChanged<bool>? onDraftChanged;
  final bool isSaving;
  final String? errorText;

  @override
  State<ManualFoodLogForm> createState() => _ManualFoodLogFormState();
}

class _ManualFoodLogFormState extends State<ManualFoodLogForm> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _caloriesController = TextEditingController();
  final _fiberController = TextEditingController();
  final _proteinController = TextEditingController();
  final _fatController = TextEditingController();
  final _carbohydratesController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final entry = widget.initialEntry;
    if (entry == null) return;
    _nameController.text = entry.name;
    _caloriesController.text = entry.nutrition.calories?.toString() ?? '';
    _fiberController.text = entry.nutrition.fiberG?.toString() ?? '';
    _proteinController.text = entry.nutrition.proteinG?.toString() ?? '';
    _fatController.text = entry.nutrition.fatG?.toString() ?? '';
    _carbohydratesController.text = entry.nutrition.carbsG?.toString() ?? '';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _caloriesController.dispose();
    _fiberController.dispose();
    _proteinController.dispose();
    _fatController.dispose();
    _carbohydratesController.dispose();
    super.dispose();
  }

  String? _requiredName(String? value) =>
      value == null || value.trim().isEmpty ? 'Enter a food name' : null;

  String? _requiredNumber(String? value) {
    if (value == null || value.trim().isEmpty) return 'Enter calories';
    return _validateNumber(value);
  }

  String? _optionalNumber(String? value) =>
      value == null || value.trim().isEmpty ? null : _validateNumber(value);

  String? _validateNumber(String value) {
    final number = double.tryParse(value.trim());
    if (number == null || !number.isFinite || number < 0) {
      return 'Enter a valid non-negative number';
    }
    return null;
  }

  double? _optionalValue(TextEditingController controller) {
    final value = controller.text.trim();
    return value.isEmpty ? null : double.parse(value);
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final now = DateTime.now();
    final initialEntry = widget.initialEntry;
    widget.onSubmit(
      FoodLogEntry(
        id: initialEntry?.id ?? const Uuid().v4(),
        date: initialEntry?.date ?? DateTime(now.year, now.month, now.day),
        name: _nameController.text.trim(),
        categoryId: initialEntry?.categoryId,
        nutrition: NutritionValues(
          calories: _optionalValue(_caloriesController),
          fiberG: _optionalValue(_fiberController),
          proteinG: _optionalValue(_proteinController),
          fatG: _optionalValue(_fatController),
          carbsG: _optionalValue(_carbohydratesController),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _formKey,
    onChanged: () => widget.onDraftChanged?.call(
      [
        _nameController,
        _caloriesController,
        _fiberController,
        _proteinController,
        _fatController,
        _carbohydratesController,
      ].any((controller) => controller.text.isNotEmpty),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) => Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.header != null) ...[
                    widget.header!,
                    const SizedBox(height: 12),
                  ],
                  if (widget.categorySelector != null) ...[
                    widget.categorySelector!,
                    const SizedBox(height: 12),
                  ],
                  TextFormField(
                    key: const Key('food-name-field'),
                    enabled: !widget.isSaving,
                    controller: _nameController,
                    decoration: const InputDecoration(labelText: 'Food name'),
                    textCapitalization: TextCapitalization.sentences,
                    validator: _requiredName,
                  ),
                  TextFormField(
                    key: const Key('calories-field'),
                    enabled: !widget.isSaving,
                    controller: _caloriesController,
                    decoration: const InputDecoration(labelText: 'Calories'),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: widget.initialEntry == null
                        ? _requiredNumber
                        : _optionalNumber,
                  ),
                  TextFormField(
                    key: const Key('fiber-field'),
                    enabled: !widget.isSaving,
                    controller: _fiberController,
                    decoration: const InputDecoration(
                      labelText: 'Fiber (g) · optional',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: _optionalNumber,
                  ),
                  TextFormField(
                    key: const Key('protein-field'),
                    enabled: !widget.isSaving,
                    controller: _proteinController,
                    decoration: const InputDecoration(
                      labelText: 'Protein (g) · optional',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: _optionalNumber,
                  ),
                  TextFormField(
                    key: const Key('fat-field'),
                    enabled: !widget.isSaving,
                    controller: _fatController,
                    decoration: const InputDecoration(
                      labelText: 'Fat (g) · optional',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: _optionalNumber,
                  ),
                  TextFormField(
                    key: const Key('carbohydrates-field'),
                    enabled: !widget.isSaving,
                    controller: _carbohydratesController,
                    decoration: const InputDecoration(
                      labelText: 'Carbohydrates (g) · optional',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: _optionalNumber,
                  ),
                ],
              ),
            ),
          ),
          // Keep room for the fields when the keyboard leaves little height.
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: constraints.maxHeight / 2),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.errorText != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        widget.errorText!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: widget.isSaving ? null : _submit,
                        child: Text(
                          widget.initialEntry == null
                              ? 'Add food'
                              : 'Save changes',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
