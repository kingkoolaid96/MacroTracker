import 'package:flutter/material.dart';
import '../../../core/format/numeric_policy.dart';
import '../domain/weight_entry.dart';

/// Manual form for creating or editing a dated weight measurement.
class WeightEntryForm extends StatefulWidget {
  const WeightEntryForm({
    super.key,
    required this.onSaved,
    this.initialEntry,
    this.initialDate,
  });

  final WeightEntry? initialEntry;
  final DateTime? initialDate;
  final ValueChanged<WeightEntry> onSaved;

  @override
  State<WeightEntryForm> createState() => _WeightEntryFormState();
}

class _WeightEntryFormState extends State<WeightEntryForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _weightController;
  late DateTime _date;
  late WeightUnit _unit;
  bool _weightEdited = false;
  int _unitRevision = 0;

  bool get _preserveInitialValue =>
      !_weightEdited &&
      widget.initialEntry != null &&
      _unit == widget.initialEntry!.unit;

  @override
  void initState() {
    super.initState();
    final entry = widget.initialEntry;
    _weightController = TextEditingController(
      text: entry == null ? '' : editableTwoDecimals(entry.value),
    );
    _date = entry?.date ?? widget.initialDate ?? DateTime.now();
    _unit = entry?.unit ?? WeightUnit.kg;
  }

  @override
  void dispose() {
    _weightController.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );
    if (selected != null) setState(() => _date = selected);
  }

  Future<void> _changeUnit(WeightUnit? unit) async {
    if (unit == null || unit == _unit) return;
    // Reset the dropdown while the confirmation is pending. A dismissed dialog
    // must leave both the selected unit and the original measurement intact.
    setState(() => _unitRevision++);
    if (widget.initialEntry == null) {
      setState(() => _unit = unit);
      return;
    }
    final displayed = _weightController.text.trim();
    final restoresOriginal =
        !_weightEdited && unit == widget.initialEntry!.unit;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('Change weight unit?'),
        content: Text(
          restoresOriginal
              ? 'Returning to ${unit.abbreviation} will preserve the original saved weight with its full precision. Values are not converted. Proceed?'
              : 'Values are not converted. The displayed number will be saved as '
                    '${displayed.isEmpty ? "the entered value" : displayed} ${unit.abbreviation}. '
                    'This changes the physical weight. Proceed?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Proceed'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      _unit = unit;
      _unitRevision++;
    });
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final value = _preserveInitialValue
        ? widget.initialEntry!.value
        : double.parse(_weightController.text.trim());
    widget.onSaved(WeightEntry(date: _date, value: value, unit: _unit));
  }

  String _dateLabel(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) => Form(
    key: _formKey,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton.icon(
          key: const ValueKey('weight-entry-date'),
          onPressed: _selectDate,
          icon: const Icon(Icons.calendar_today),
          label: Text(_dateLabel(_date)),
        ),
        TextFormField(
          key: const ValueKey('weight-entry-value'),
          controller: _weightController,
          decoration: const InputDecoration(labelText: 'Weight'),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => _weightEdited = true,
          validator: (text) {
            if (_preserveInitialValue) return null;
            final input = text?.trim() ?? '';
            final value = double.tryParse(input);
            if (value == null || !value.isFinite || value <= 0) {
              return 'Enter a finite weight greater than zero';
            }
            if (!isTwoDecimalInput(input)) {
              return 'Use at most 2 decimal places';
            }
            return null;
          },
        ),
        KeyedSubtree(
          key: const ValueKey('weight-entry-unit'),
          child: DropdownButtonFormField<WeightUnit>(
            key: ValueKey('weight-unit-${_unit.name}-$_unitRevision'),
            initialValue: _unit,
            decoration: InputDecoration(
              labelText: 'Unit',
              helperMaxLines: 3,
              helperText:
                  widget.initialEntry != null &&
                      _unit != widget.initialEntry!.unit
                  ? 'Changing units keeps the displayed number; it does not convert weight.'
                  : null,
            ),
            items: [
              for (final unit in WeightUnit.values)
                DropdownMenuItem(value: unit, child: Text(unit.abbreviation)),
            ],
            onChanged: _changeUnit,
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey('weight-entry-save'),
          onPressed: _submit,
          child: const Text('Save weight'),
        ),
      ],
    ),
  );
}
