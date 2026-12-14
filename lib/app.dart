import 'package:flutter/material.dart';

import 'core/data/local_macro_store.dart';
import 'core/theme/app_theme.dart';
import 'features/app_updates/presentation/app_update_ui.dart';
import 'features/food_log/presentation/food_diary_screen.dart';
import 'features/food_log/presentation/food_log_screen.dart';
import 'features/food_search/food_search_sources.dart';
import 'features/food_search/food_sources_controller.dart';
import 'features/home/presentation/home_screen.dart';
import 'features/settings/presentation/settings_screen.dart';
import 'features/weight/data/weight_entry_store.dart';
import 'features/weight/presentation/weight_history_screen.dart';

/// The app shell; storage and network sources are injected for testability.
class MacroTrackerApp extends StatefulWidget {
  const MacroTrackerApp({
    super.key,
    required this.macroStore,
    required this.weightStore,
    required this.searchSources,
    this.foodSourcesController,
    this.updateController,
  });

  final LocalMacroStore macroStore;
  final WeightEntryStore weightStore;
  final List<FoodSearchSource> searchSources;
  final FoodSourcesController? foodSourcesController;
  final UpdateController? updateController;

  @override
  State<MacroTrackerApp> createState() => _MacroTrackerAppState();
}

class _MacroTrackerAppState extends State<MacroTrackerApp> {
  late bool forestDusk = widget.macroStore.loadForestDusk();
  bool appearanceUnknown = false;

  Future<void> _saveAppearance(bool value) async {
    try {
      await widget.macroStore.saveForestDusk(value);
    } catch (error, stack) {
      // Hive may report a compaction error after committing the write.
      bool? actual;
      try {
        actual = widget.macroStore.loadForestDusk();
      } catch (_) {
        // A closed or otherwise unreadable box cannot establish the result.
      }
      if (mounted) {
        setState(() {
          appearanceUnknown = actual == null;
          if (actual != null) forestDusk = actual;
        });
      }
      Error.throwWithStackTrace(AppearanceSaveException(error, actual), stack);
    }
    if (mounted) setState(() => forestDusk = value);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MacroTracker',
      theme: SolarTheme.build(forestDusk: forestDusk),
      home: _HomeRoute(
        macroStore: widget.macroStore,
        weightStore: widget.weightStore,
        searchSources: widget.searchSources,
        foodSourcesController: widget.foodSourcesController,
        updateController: widget.updateController,
        forestDusk: forestDusk,
        appearanceUnknown: appearanceUnknown,
        onSaveAppearance: _saveAppearance,
      ),
    );
  }
}

class _HomeRoute extends StatelessWidget {
  const _HomeRoute({
    required this.macroStore,
    required this.weightStore,
    required this.searchSources,
    this.foodSourcesController,
    this.updateController,
    required this.forestDusk,
    required this.appearanceUnknown,
    required this.onSaveAppearance,
  });

  final LocalMacroStore macroStore;
  final WeightEntryStore weightStore;
  final List<FoodSearchSource> searchSources;
  final FoodSourcesController? foodSourcesController;
  final UpdateController? updateController;
  final bool forestDusk;
  final bool appearanceUnknown;
  final Future<void> Function(bool) onSaveAppearance;

  @override
  Widget build(BuildContext context) => HomeScreen(
    store: macroStore,
    updateController: updateController,
    onOpenSettings: () => Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          forestDusk: forestDusk,
          appearanceUnknown: appearanceUnknown,
          onSaveAppearance: onSaveAppearance,
          updateController: updateController,
        ),
      ),
    ),
    onAddFood: (date) async {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => FoodLogScreen(
            store: macroStore,
            selectedDate: date,
            searchSources: searchSources,
            accessController: foodSourcesController,
          ),
        ),
      );
    },
    onOpenFoodDiary: (date) async {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) =>
              FoodDiaryScreen(store: macroStore, selectedDate: date),
        ),
      );
    },
    onOpenWeightHistory: () {
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => WeightHistoryScreen(store: weightStore),
        ),
      );
    },
  );
}
