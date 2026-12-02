import 'package:flutter/material.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;

import 'app.dart';
import 'core/data/local_macro_store.dart';
import 'features/food_search/food_search_sources.dart';
import 'features/weight/data/weight_entry_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();

  final macroBox = await Hive.openBox<String>('macroTracker');
  final macroStore = LocalMacroStore(macroBox);
  final weightStore = await WeightEntryStore.open();
  final httpClient = http.Client();

  runApp(
    MacroTrackerApp(
      macroStore: macroStore,
      weightStore: weightStore,
      // FDC is injectable once the app's API-key configuration is selected.
      searchSources: [OpenFoodFactsFoodSearchSource(client: httpClient)],
    ),
  );
}
