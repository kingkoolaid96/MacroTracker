import 'package:flutter/material.dart';

import 'core/data/local_macro_store.dart';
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
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF426B53),
      brightness: Brightness.dark,
    );

    final theme = ThemeData(
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      useMaterial3: true,
    );
    final typography = theme.typography;

    return MaterialApp(
      title: 'MacroTracker',
      theme: theme.copyWith(
        typography: typography.copyWith(
          englishLike: _largerPrincipalText(typography.englishLike),
          dense: _largerPrincipalText(typography.dense),
          tall: _largerPrincipalText(typography.tall),
        ),
      ),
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

// Adjust script-specific geometry, keeping Material's colors and accessibility
// text scaling intact for every locale.
TextTheme _largerPrincipalText(TextTheme text) => text.copyWith(
  bodySmall: text.bodySmall?.apply(fontSizeDelta: 1),
  bodyMedium: text.bodyMedium?.apply(fontSizeDelta: 1),
  bodyLarge: text.bodyLarge?.apply(fontSizeDelta: 1),
  labelSmall: text.labelSmall?.apply(fontSizeDelta: 1),
  labelMedium: text.labelMedium?.apply(fontSizeDelta: 1),
  labelLarge: text.labelLarge?.apply(fontSizeDelta: 1),
  titleSmall: text.titleSmall?.apply(fontSizeDelta: 1),
  titleMedium: text.titleMedium?.apply(fontSizeDelta: 1),
  titleLarge: text.titleLarge?.apply(fontSizeDelta: 1),
);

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
