import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/domain/daily_totals.dart';
import '../../../core/format/numeric_policy.dart';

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

class _ManualFoodLogFormState extends State<ManualFoodLogForm>
    with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final _nameField = GlobalKey();
  final _caloriesField = GlobalKey();
  final _fiberField = GlobalKey();
  final _proteinField = GlobalKey();
  final _fatField = GlobalKey();
  final _carbohydratesField = GlobalKey();
  final _nameFocus = FocusNode();
  final _caloriesFocus = FocusNode();
  final _fiberFocus = FocusNode();
  final _proteinFocus = FocusNode();
  final _fatFocus = FocusNode();
  final _carbohydratesFocus = FocusNode();
  GlobalKey? _revealTarget;
  FocusNode? _revealFocus;
  FocusNode? _expectedFocus;
  int _revealGeneration = 0;
  Timer? _revealTimer;
  final _nameController = TextEditingController();
  final _caloriesController = TextEditingController();
  final _fiberController = TextEditingController();
  final _proteinController = TextEditingController();
  final _fatController = TextEditingController();
  final _carbohydratesController = TextEditingController();

  final _edited = <TextEditingController>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addListener(_focusChanged);
    final entry = widget.initialEntry;
    if (entry == null) return;
    _nameController.text = entry.name;
    _caloriesController.text = entry.nutrition.calories == null
        ? ''
        : editableWhole(entry.nutrition.calories!);
    _fiberController.text = entry.nutrition.fiberG == null
        ? ''
        : editableWhole(entry.nutrition.fiberG!);
    _proteinController.text = entry.nutrition.proteinG == null
        ? ''
        : editableWhole(entry.nutrition.proteinG!);
    _fatController.text = entry.nutrition.fatG == null
        ? ''
        : editableWhole(entry.nutrition.fatG!);
    _carbohydratesController.text = entry.nutrition.carbsG == null
        ? ''
        : editableWhole(entry.nutrition.carbsG!);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FocusManager.instance.removeListener(_focusChanged);
    _revealGeneration++;
    _revealTimer?.cancel();
    _nameFocus.dispose();
    _caloriesFocus.dispose();
    _fiberFocus.dispose();
    _proteinFocus.dispose();
    _fatFocus.dispose();
    _carbohydratesFocus.dispose();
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
    if (!isWholeInput(value.trim())) {
      return 'Use a whole number';
    }
    return null;
  }

  double? _optionalValue(TextEditingController controller, double? original) {
    if (widget.initialEntry != null && !_edited.contains(controller)) {
      return original;
    }
    final value = controller.text.trim();
    return value.isEmpty ? null : double.parse(value);
  }

  GlobalKey? get _firstInvalidField {
    if (_requiredName(_nameController.text) != null) return _nameField;
    final caloriesError = widget.initialEntry == null
        ? _requiredNumber(_caloriesController.text)
        : _optionalNumber(_caloriesController.text);
    if (caloriesError != null) return _caloriesField;
    if (_optionalNumber(_fiberController.text) != null) return _fiberField;
    if (_optionalNumber(_proteinController.text) != null) return _proteinField;
    if (_optionalNumber(_fatController.text) != null) return _fatField;
    if (_optionalNumber(_carbohydratesController.text) != null) {
      return _carbohydratesField;
    }
    return null;
  }

  FocusNode? _focusForField(GlobalKey? field) => field == _nameField
      ? _nameFocus
      : field == _caloriesField
      ? _caloriesFocus
      : field == _fiberField
      ? _fiberFocus
      : field == _proteinField
      ? _proteinFocus
      : field == _fatField
      ? _fatFocus
      : field == _carbohydratesField
      ? _carbohydratesFocus
      : null;

  void _cancelReveal() {
    _revealGeneration++;
    _revealTimer?.cancel();
    _revealTarget = null;
    _revealFocus = null;
    _expectedFocus = null;
  }

  void _focusChanged() {
    if (_revealTarget != null &&
        FocusManager.instance.primaryFocus != _expectedFocus) {
      _cancelReveal();
    }
  }

  @override
  void didChangeMetrics() {
    // Do not resurrect a validation reveal after the user selects another field.
    if (_revealTarget != null && _revealFocus?.hasPrimaryFocus == true) {
      _scheduleInvalidReveal();
    }
  }

  void _scheduleInvalidReveal() {
    final generation = ++_revealGeneration;
    final field = _revealTarget;
    _revealTimer?.cancel();
    void reveal() {
      if (!mounted ||
          generation != _revealGeneration ||
          field == null ||
          field != _revealTarget ||
          field != _firstInvalidField ||
          FocusManager.instance.primaryFocus != _expectedFocus) {
        return;
      }
      if (ModalRoute.of(context)?.isCurrent == false) return;
      final target = field.currentContext;
      if (target == null || !target.mounted) return;
      var hidden = false;
      target.visitAncestorElements((element) {
        if (element.widget is Offstage &&
            (element.widget as Offstage).offstage) {
          hidden = true;
          return false;
        }
        return true;
      });
      if (hidden) return;
      Scrollable.ensureVisible(target, alignment: 0);
    }

    // Validation and InputDecorator's error transition lay out in later frames.
    WidgetsBinding.instance.addPostFrameCallback((_) => reveal());
    _revealTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted || generation != _revealGeneration) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => reveal());
      WidgetsBinding.instance.ensureVisualUpdate();
    });
  }

  void _submit() {
    _cancelReveal();
    if (!_formKey.currentState!.validate()) {
      final field = _firstInvalidField;
      final focus = _focusForField(field);
      _revealTarget = field;
      _revealFocus = focus;
      if (View.of(context).viewInsets.bottom > 0 && focus != null) {
        _expectedFocus = focus;
        focus.requestFocus();
      } else {
        _expectedFocus = FocusManager.instance.primaryFocus;
      }
      _scheduleInvalidReveal();
      return;
    }
    _cancelReveal();
    final now = DateTime.now();
    final initialEntry = widget.initialEntry;
    widget.onSubmit(
      FoodLogEntry(
        id: initialEntry?.id ?? const Uuid().v4(),
        date: initialEntry?.date ?? DateTime(now.year, now.month, now.day),
        name: _nameController.text.trim(),
        categoryId: initialEntry?.categoryId,
        serving: initialEntry?.serving,
        nutrition: NutritionValues(
          calories: _optionalValue(
            _caloriesController,
            initialEntry?.nutrition.calories,
          ),
          fiberG: _optionalValue(
            _fiberController,
            initialEntry?.nutrition.fiberG,
          ),
          proteinG: _optionalValue(
            _proteinController,
            initialEntry?.nutrition.proteinG,
          ),
          fatG: _optionalValue(_fatController, initialEntry?.nutrition.fatG),
          carbsG: _optionalValue(
            _carbohydratesController,
            initialEntry?.nutrition.carbsG,
          ),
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
                  // Floating labels paint above their field's layout bounds.
                  // Include that space in each reveal target so scrolling to
                  // its top doesn't clip the label or overlap the prior field.
                  Padding(
                    padding: EdgeInsets.only(
                      top: MediaQuery.textScalerOf(context).scale(8),
                    ),
                    key: _nameField,
                    child: TextFormField(
                      key: const Key('food-name-field'),
                      focusNode: _nameFocus,
                      enabled: !widget.isSaving,
                      controller: _nameController,
                      decoration: const InputDecoration(
                        labelText: 'Food name',
                        errorMaxLines: 3,
                      ),
                      textCapitalization: TextCapitalization.sentences,
                      validator: _requiredName,
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(
                      top: MediaQuery.textScalerOf(context).scale(8),
                    ),
                    key: _caloriesField,
                    child: TextFormField(
                      key: const Key('calories-field'),
                      focusNode: _caloriesFocus,
                      enabled: !widget.isSaving,
                      controller: _caloriesController,
                      onChanged: (_) => _edited.add(_caloriesController),
                      decoration: const InputDecoration(
                        labelText: 'Calories',
                        errorMaxLines: 3,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: widget.initialEntry == null
                          ? _requiredNumber
                          : _optionalNumber,
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(
                      top: MediaQuery.textScalerOf(context).scale(8),
                    ),
                    key: _fiberField,
                    child: TextFormField(
                      key: const Key('fiber-field'),
                      focusNode: _fiberFocus,
                      enabled: !widget.isSaving,
                      controller: _fiberController,
                      onChanged: (_) => _edited.add(_fiberController),
                      decoration: const InputDecoration(
                        labelText: 'Fiber (g) · optional',
                        errorMaxLines: 3,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: _optionalNumber,
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(
                      top: MediaQuery.textScalerOf(context).scale(8),
                    ),
                    key: _proteinField,
                    child: TextFormField(
                      key: const Key('protein-field'),
                      focusNode: _proteinFocus,
                      enabled: !widget.isSaving,
                      controller: _proteinController,
                      onChanged: (_) => _edited.add(_proteinController),
                      decoration: const InputDecoration(
                        labelText: 'Protein (g) · optional',
                        errorMaxLines: 3,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: _optionalNumber,
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(
                      top: MediaQuery.textScalerOf(context).scale(8),
                    ),
                    key: _fatField,
                    child: TextFormField(
                      key: const Key('fat-field'),
                      focusNode: _fatFocus,
                      enabled: !widget.isSaving,
                      controller: _fatController,
                      onChanged: (_) => _edited.add(_fatController),
                      decoration: const InputDecoration(
                        labelText: 'Fat (g) · optional',
                        errorMaxLines: 3,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: _optionalNumber,
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(
                      top: MediaQuery.textScalerOf(context).scale(8),
                    ),
                    key: _carbohydratesField,
                    child: TextFormField(
                      key: const Key('carbohydrates-field'),
                      focusNode: _carbohydratesFocus,
                      enabled: !widget.isSaving,
                      controller: _carbohydratesController,
                      onChanged: (_) => _edited.add(_carbohydratesController),
                      decoration: const InputDecoration(
                        labelText: 'Carbohydrates (g) · optional',
                        errorMaxLines: 3,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: _optionalNumber,
                    ),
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
