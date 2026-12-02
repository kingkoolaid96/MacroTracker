import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/domain/daily_totals.dart';

/// Reusable form for logging one food portion without persistence concerns.
class ManualFoodLogForm extends StatefulWidget {
  const ManualFoodLogForm({
    super.key,
    required this.onSubmit,
    this.initialEntry,
  });

  final ValueChanged<FoodLogEntry> onSubmit;
  final FoodLogEntry? initialEntry;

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
    _caloriesController.text = entry.nutrition.calories.toString();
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
        nutrition: NutritionValues(
          calories: double.parse(_caloriesController.text.trim()),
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
    child: ListView(
      padding: const EdgeInsets.all(16),
      shrinkWrap: true,
      children: [
        TextFormField(
          key: const Key('food-name-field'),
          controller: _nameController,
          decoration: const InputDecoration(labelText: 'Food name'),
          textCapitalization: TextCapitalization.sentences,
          validator: _requiredName,
        ),
        TextFormField(
          key: const Key('calories-field'),
          controller: _caloriesController,
          decoration: const InputDecoration(labelText: 'Calories'),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: _requiredNumber,
        ),
        TextFormField(
          key: const Key('fiber-field'),
          controller: _fiberController,
          decoration: const InputDecoration(labelText: 'Fiber (g) · optional'),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: _optionalNumber,
        ),
        TextFormField(
          key: const Key('protein-field'),
          controller: _proteinController,
          decoration: const InputDecoration(
            labelText: 'Protein (g) · optional',
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: _optionalNumber,
        ),
        TextFormField(
          key: const Key('fat-field'),
          controller: _fatController,
          decoration: const InputDecoration(labelText: 'Fat (g) · optional'),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: _optionalNumber,
        ),
        TextFormField(
          key: const Key('carbohydrates-field'),
          controller: _carbohydratesController,
          decoration: const InputDecoration(
            labelText: 'Carbohydrates (g) · optional',
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: _optionalNumber,
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _submit,
          child: Text(
            widget.initialEntry == null ? 'Add food' : 'Save changes',
          ),
        ),
      ],
    ),
  );
}
