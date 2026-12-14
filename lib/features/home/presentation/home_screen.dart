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
  final VoidCallback? onOpenWeightHistory;
  final UpdateController? updateController;
  final VoidCallback? onOpenSettings;

  const HomeScreen({
    super.key,
    required this.store,
    this.initialDate,
    this.onAddFood,
    this.onOpenWeightHistory,
    this.updateController,
    this.onOpenSettings,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late DateTime _selectedDate;
  late AppSettings _settings;
  late List<FoodLogEntry> _foods;
  late List<CalorieAdjustment> _adjustments;
  bool _foodDeletePending = false;
  bool _foodDeleteError = false;

  @override
  void initState() {
    super.initState();
    final date = widget.initialDate ?? DateTime.now();
    _selectedDate = DateTime(date.year, date.month, date.day);
    _settings = widget.store.loadSettings() ?? AppSettings();
    _foods = widget.store.listFoodEntries();
    _adjustments = widget.store.listCalorieAdjustments();
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      _settings = widget.store.loadSettings() ?? AppSettings();
      _foods = widget.store.listFoodEntries();
      _adjustments = widget.store.listCalorieAdjustments();
      _foodDeletePending = false;
      _foodDeleteError = false;
    }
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
    final earliest = DateTime(1900);
    final latest = DateTime(2200, 12, 31);
    final date = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: _selectedDate.isBefore(earliest) ? _selectedDate : earliest,
      lastDate: _selectedDate.isAfter(latest) ? _selectedDate : latest,
    );
    if (date != null && mounted) setState(() => _selectedDate = date);
  }

  Future<void> _openFood(DateTime date) async {
    await widget.onAddFood?.call(date);
    if (!mounted || _foodDeletePending) return;
    setState(() {
      _foods = widget.store.listFoodEntries();
      _adjustments = widget.store.listCalorieAdjustments();
    });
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
      bottomNavigationBar: _foodDeleteError
          ? MaterialBanner(
              content: const Text('Could not delete food. Please try again.'),
              actions: [
                TextButton(
                  onPressed: () => setState(() => _foodDeleteError = false),
                  child: const Text('Dismiss'),
                ),
              ],
            )
          : null,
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
          IconButton(
            tooltip: 'Weight history',
            onPressed: widget.onOpenWeightHistory,
            icon: const Icon(Icons.monitor_weight_outlined),
          ),
          if (widget.updateController != null)
            AppUpdateButton(
              controller: widget.updateController!,
              onOpenSettings: widget.onOpenSettings,
            )
          else
            IconButton(
              tooltip: 'Settings',
              onPressed: widget.onOpenSettings,
              icon: const Icon(Icons.settings_outlined),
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
                    ? LinearGradient(
                        colors: [
                          SolarPalette.of(context).twilight,
                          SolarPalette.of(context).card,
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
                      onFoodDeletePendingChanged: (pending) {
                        _foodDeletePending = pending;
                      },
                      onFoodDeleteError: () {
                        if (mounted) setState(() => _foodDeleteError = true);
                      },
                      onChanged: () {
                        if (!mounted) return;
                        setState(() {
                          _foods = widget.store.listFoodEntries();
                          _adjustments = widget.store.listCalorieAdjustments();
                        });
                      },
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
