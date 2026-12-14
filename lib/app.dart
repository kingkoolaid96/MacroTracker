import 'package:flutter/material.dart';

import 'core/data/local_macro_store.dart';
import 'core/theme/app_theme.dart';
import 'features/app_updates/presentation/app_update_ui.dart';
import 'features/food_log/presentation/food_diary_screen.dart';
import 'features/food_log/presentation/food_log_screen.dart';
import 'features/food_search/food_search_sources.dart';
import 'features/food_search/food_sources_controller.dart';
import 'features/home/presentation/home_screen.dart';
import 'features/weight/data/weight_entry_store.dart';
import 'features/weight/presentation/weight_history_screen.dart';

/// The app shell; storage and network sources are injected for testability.
class MacroTrackerApp extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MacroTracker',
      theme: SolarTheme.build(),
      home: _HomeRoute(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: searchSources,
        foodSourcesController: foodSourcesController,
        updateController: updateController,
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
  });

  final LocalMacroStore macroStore;
  final WeightEntryStore weightStore;
  final List<FoodSearchSource> searchSources;
  final FoodSourcesController? foodSourcesController;
  final UpdateController? updateController;

  @override
  Widget build(BuildContext context) => HomeScreen(
    store: macroStore,
    updateController: updateController,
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
