import 'package:flutter/material.dart';

import '../../../core/domain/daily_totals.dart';

/// A draft of the macro bars the user wants to display and their order.
class MacroPreferencesSelection {
  final Set<Nutrient> enabledNutrients;
  final List<Nutrient> nutrientOrder;

  MacroPreferencesSelection({
    required Set<Nutrient> enabledNutrients,
    required List<Nutrient> nutrientOrder,
  }) : enabledNutrients = Set.unmodifiable(enabledNutrients),
       nutrientOrder = List.unmodifiable(nutrientOrder);
}

/// Dialog for choosing macro bars and their left-to-right order.
class MacroPreferencesDialog extends StatefulWidget {
  final Set<Nutrient> enabledNutrients;
  final List<Nutrient> nutrientOrder;

  const MacroPreferencesDialog({
    super.key,
    required this.enabledNutrients,
    required this.nutrientOrder,
  });

  @override
  State<MacroPreferencesDialog> createState() => _MacroPreferencesDialogState();
}

class _MacroPreferencesDialogState extends State<MacroPreferencesDialog> {
  late final Set<Nutrient> _enabledNutrients = {...widget.enabledNutrients};
  late final List<Nutrient> _nutrientOrder = [...widget.nutrientOrder];

  void _reorder(int oldIndex, int newIndex) {
    setState(() {
      final nutrient = _nutrientOrder.removeAt(oldIndex);
      _nutrientOrder.insert(newIndex, nutrient);
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Customize macro bars'),
    content: SizedBox(
      width: 360,
      height: 320,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Toggle bars and drag to set their left-to-right order.'),
          const SizedBox(height: 8),
          Expanded(
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemCount: _nutrientOrder.length,
              onReorderItem: _reorder,
              itemBuilder: (context, index) {
                final nutrient = _nutrientOrder[index];
                return ListTile(
                  key: ValueKey('macro-row-${nutrient.name}'),
                  contentPadding: EdgeInsets.zero,
                  leading: Checkbox(
                    key: ValueKey('macro-enabled-${nutrient.name}'),
                    value: _enabledNutrients.contains(nutrient),
                    onChanged: (enabled) {
                      setState(() {
                        if (enabled == true) {
                          _enabledNutrients.add(nutrient);
                        } else {
                          _enabledNutrients.remove(nutrient);
                        }
                      });
                    },
                  ),
                  title: Text(_label(nutrient)),
                  trailing: ReorderableDragStartListener(
                    key: ValueKey('macro-order-handle-${nutrient.name}'),
                    index: index,
                    child: const Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(Icons.drag_handle),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(
          MacroPreferencesSelection(
            enabledNutrients: _enabledNutrients,
            nutrientOrder: _nutrientOrder,
          ),
        ),
        child: const Text('Save'),
      ),
    ],
  );

  String _label(Nutrient nutrient) => switch (nutrient) {
    Nutrient.fiber => 'Fiber',
    Nutrient.protein => 'Protein',
    Nutrient.fat => 'Fat',
    Nutrient.carbohydrates => 'Carbohydrates',
  };
}
