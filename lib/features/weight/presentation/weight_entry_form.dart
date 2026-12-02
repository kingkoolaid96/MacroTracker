import 'package:flutter/material.dart';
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

  @override
  void initState() {
    super.initState();
    final entry = widget.initialEntry;
    _weightController = TextEditingController(
      text: entry?.value.toString() ?? '',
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

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final value = double.parse(_weightController.text.trim());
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
          validator: (text) {
            final value = double.tryParse(text?.trim() ?? '');
            if (value == null || !value.isFinite || value <= 0) {
              return 'Enter a finite weight greater than zero';
            }
            return null;
          },
        ),
        DropdownButtonFormField<WeightUnit>(
          key: const ValueKey('weight-entry-unit'),
          initialValue: _unit,
          decoration: const InputDecoration(labelText: 'Unit'),
          items: [
            for (final unit in WeightUnit.values)
              DropdownMenuItem(value: unit, child: Text(unit.abbreviation)),
          ],
          onChanged: (unit) {
            if (unit != null) setState(() => _unit = unit);
          },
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
