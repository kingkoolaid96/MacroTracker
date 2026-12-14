import 'package:flutter/material.dart';
import 'package:macro_tracker/core/theme/app_theme.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/app_settings.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/app_updates/presentation/app_update_ui.dart';
import 'package:macro_tracker/features/home/presentation/macro_preferences_dialog.dart';
import 'package:macro_tracker/features/home/presentation/widgets/home_dashboard.dart';
import 'package:macro_tracker/features/home/presentation/widgets/home_garden_sprig.dart';
import 'package:macro_tracker/features/food_log/presentation/food_diary_screen.dart';

/// Persisted, standalone home screen. Navigation callbacks leave app routing to
/// the embedding application; all home-owned data remains in [LocalMacroStore].
class HomeScreen extends StatefulWidget {
  final LocalMacroStore store;
  final DateTime? initialDate;
  final Future<void> Function(DateTime)? onAddFood;
  final Future<void> Function(DateTime)? onOpenFoodDiary;
  final VoidCallback? onOpenWeightHistory;
  final UpdateController? updateController;

  const HomeScreen({
    super.key,
    required this.store,
    this.initialDate,
    this.onAddFood,
    this.onOpenFoodDiary,
    this.onOpenWeightHistory,
    this.updateController,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late DateTime _selectedDate;
  late AppSettings _settings;
  late List<FoodLogEntry> _foods;
  late List<CalorieAdjustment> _adjustments;
  int _calorieEntrySequence = 0;

  @override
  void initState() {
    super.initState();
    final date = widget.initialDate ?? DateTime.now();
    _selectedDate = DateTime(date.year, date.month, date.day);
    _settings = widget.store.loadSettings() ?? AppSettings();
    _foods = widget.store.listFoodEntries();
    _adjustments = widget.store.listCalorieAdjustments();
  }

  DailyTotals get _totals => DailyTotals.forDay(
    _selectedDate,
    foods: _foods,
    calorieAdjustments: _adjustments,
  );

  void _selectRelativeDay(int amount) => setState(() {
    _selectedDate = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day + amount,
    );
  });

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );
    if (date != null && mounted) setState(() => _selectedDate = date);
  }

  Future<void> _openFood(DateTime date) async {
    await widget.onAddFood?.call(date);
    if (!mounted) return;
    setState(() {
      _foods = widget.store.listFoodEntries();
      _adjustments = widget.store.listCalorieAdjustments();
    });
  }

  Future<void> _openDiary(DateTime date) async {
    await widget.onOpenFoodDiary?.call(date);
    if (!mounted) return;
    setState(() {
      _foods = widget.store.listFoodEntries();
      _adjustments = widget.store.listCalorieAdjustments();
    });
  }

  Future<void> _addCalories() async {
    final calories = await showDialog<double>(
      context: context,
      builder: (context) => const _AddCaloriesDialog(),
    );
    if (calories == null || !mounted) return;

    final entry = FoodLogEntry(
      id: 'home-calories-${DateTime.now().microsecondsSinceEpoch}-${_calorieEntrySequence++}',
      date: _selectedDate,
      name: 'Added calories',
      nutrition: NutritionValues(calories: calories),
    );
    try {
      await widget.store.addFoodEntry(entry);
      if (mounted) setState(() => _foods = widget.store.listFoodEntries());
    } catch (_) {
      if (mounted) {
        setState(() => _foods = widget.store.listFoodEntries());
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save calories. Please try again.'),
          ),
        );
      }
    }
  }

  Future<void> _configureMacros() async {
    final selection = await showDialog<MacroPreferencesSelection>(
      context: context,
      builder: (context) => MacroPreferencesDialog(
        enabledNutrients: _settings.enabledNutrients,
        nutrientOrder: _settings.nutrientOrder,
      ),
    );
    if (selection == null || !mounted) return;
    _saveSettings(
      _settings
          .withEnabledNutrients(selection.enabledNutrients)
          .withNutrientOrder(selection.nutrientOrder),
    );
  }

  void _saveSettings(AppSettings settings) {
    widget.store.saveSettings(settings);
    setState(() => _settings = settings);
  }

  Future<void> _editCalorieGoal() => _editGoal(
    title: 'Calorie goal',
    current: _settings.calorieGoal,
    unit: 'kcal',
    onSave: (value) => _saveSettings(_settings.withCalorieGoal(value)),
  );

  Future<void> _editNutrientGoal(Nutrient nutrient) => _editGoal(
    title: '${_nutrientLabel(nutrient)} goal',
    current: _settings.nutrientGoal(nutrient),
    unit: 'g',
    onSave: (value) =>
        _saveSettings(_settings.withNutrientGoal(nutrient, value)),
  );

  Future<void> _editGoal({
    required String title,
    required double? current,
    required String unit,
    required ValueChanged<double?> onSave,
  }) async {
    final value = await showDialog<double?>(
      context: context,
      builder: (context) =>
          _GoalDialog(title: title, current: current, unit: unit),
    );
    if (value != null && mounted) onSave(value == -1 ? null : value);
  }

  @override
  Widget build(BuildContext context) {
    final totals = _totals;
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Home'),
            Flexible(
              child: Padding(
                padding: EdgeInsets.only(left: 8),
                child: HomeGardenSprig(),
              ),
            ),
          ],
        ),
        actions: [
          if (widget.updateController != null)
            AppUpdateButton(controller: widget.updateController!),
          IconButton(
            tooltip: 'Food diary',
            onPressed: widget.onOpenFoodDiary == null
                ? null
                : () => _openDiary(_selectedDate),
            icon: const Icon(Icons.menu_book_outlined),
          ),
          IconButton(
            tooltip: 'Weight history',
            onPressed: widget.onOpenWeightHistory,
            icon: const Icon(Icons.monitor_weight_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              key: const Key('home-date-surface'),
              margin: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              decoration: BoxDecoration(
                gradient: Theme.of(context).brightness == Brightness.dark
                    ? const LinearGradient(
                        colors: [
                          SolarColors.deepTwilight,
                          SolarColors.glassCanopy,
                        ],
                      )
                    : LinearGradient(
                        colors: [
                          Theme.of(context).colorScheme.surfaceContainerLow,
                          Theme.of(context).colorScheme.surfaceContainerHigh,
                        ],
                      ),
                borderRadius: BorderRadius.circular(
                  SolarDecorations.radiusMedium + 2,
                ),
                border: Border.all(
                  color: Theme.of(
                    context,
                  ).colorScheme.outlineVariant.withValues(alpha: .55),
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Previous day',
                    onPressed: () => _selectRelativeDay(-1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: TextButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_today_outlined),
                      label: Text(_formatDate(_selectedDate)),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next day',
                    onPressed: () => _selectRelativeDay(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: HomeDashboard(
                          totals: totals,
                          calorieGoal: _settings.calorieGoal,
                          visibleNutrients: _settings.enabledNutrients,
                          nutrientOrder: _settings.nutrientOrder,
                          nutrientGoals: _settings.nutrientGoals,
                          onEditCalorieGoal: _editCalorieGoal,
                          onEditNutrientGoal: _editNutrientGoal,
                          onCustomizeMacros: _configureMacros,
                          onAddCalories: _addCalories,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Food log',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          TextButton.icon(
                            key: const Key('home-food-log-add'),
                            onPressed: widget.onAddFood == null
                                ? null
                                : () => _openFood(_selectedDate),
                            icon: const Icon(Icons.add),
                            label: const Text('Add food'),
                          ),
                        ],
                      ),
                    ),
                    FoodDiaryScreen(
                      store: widget.store,
                      selectedDate: _selectedDate,
                      embedded: true,
                      onChanged: () => setState(() {
                        _foods = widget.store.listFoodEntries();
                        _adjustments = widget.store.listCalorieAdjustments();
                      }),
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
}

class _GoalDialog extends StatefulWidget {
  const _GoalDialog({
    required this.title,
    required this.current,
    required this.unit,
  });

  final String title;
  final double? current;
  final String unit;

  @override
  State<_GoalDialog> createState() => _GoalDialogState();
}

class _GoalDialogState extends State<_GoalDialog> {
  late final TextEditingController controller = TextEditingController(
    text: widget.current == null ? "" : _formatGoal(widget.current!),
  );

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: controller,
      autofocus: true,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: "Daily goal (${widget.unit})"),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text("Cancel"),
      ),
      TextButton(
        onPressed: () => Navigator.pop<double>(context, -1.0),
        child: const Text("Clear"),
      ),
      FilledButton(
        onPressed: () {
          final text = controller.text.trim();
          final parsed = text.isEmpty ? null : double.tryParse(text);
          if (text.isNotEmpty &&
              (parsed == null || !parsed.isFinite || parsed < 0)) {
            return;
          }
          Navigator.pop(context, parsed);
        },
        child: const Text("Save"),
      ),
    ],
  );
}

class _AddCaloriesDialog extends StatefulWidget {
  const _AddCaloriesDialog();

  @override
  State<_AddCaloriesDialog> createState() => _AddCaloriesDialogState();
}

class _AddCaloriesDialogState extends State<_AddCaloriesDialog> {
  final controller = TextEditingController();
  String? errorText;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add calories'),
    content: TextField(
      controller: controller,
      autofocus: true,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: 'Calories (kcal)',
        errorText: errorText,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final amount = double.tryParse(controller.text.trim());
          if (amount == null || !amount.isFinite || amount <= 0) {
            setState(() => errorText = 'Enter a finite amount greater than 0.');
            return;
          }
          Navigator.pop(context, amount);
        },
        child: const Text('Add'),
      ),
    ],
  );
}

String _formatGoal(double value) =>
    value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';

String _nutrientLabel(Nutrient nutrient) => switch (nutrient) {
  Nutrient.fiber => 'Fiber',
  Nutrient.protein => 'Protein',
  Nutrient.fat => 'Fat',
  Nutrient.carbohydrates => 'Carbohydrates',
};

String _formatDate(DateTime date) {
  const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${weekdays[date.weekday - 1]}, ${months[date.month - 1]} ${date.day}';
}
