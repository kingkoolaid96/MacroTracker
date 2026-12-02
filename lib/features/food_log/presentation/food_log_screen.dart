import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/data/local_macro_store.dart';
import '../../../core/domain/daily_totals.dart';
import '../../food_search/food_search_sources.dart';
import 'manual_food_log_form.dart';

/// Search provider foods or enter a food manually, then save to the local log.
class FoodLogScreen extends StatefulWidget {
  const FoodLogScreen({
    super.key,
    required this.store,
    required this.selectedDate,
    required this.searchSources,
    this.onSaved,
  });

  final LocalMacroStore store;
  final DateTime selectedDate;
  final List<FoodSearchSource> searchSources;
  final VoidCallback? onSaved;

  @override
  State<FoodLogScreen> createState() => _FoodLogScreenState();
}

class _FoodLogScreenState extends State<FoodLogScreen> {
  final _queryController = TextEditingController();
  final _amountController = TextEditingController(text: '100');
  int _tab = 0;
  bool _loading = false;
  String? _searchError;
  List<FoodSearchResult> _results = const [];
  FoodSearchResult? _selected;

  @override
  void dispose() {
    _queryController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _queryController.text.trim();
    if (query.isEmpty || widget.searchSources.isEmpty) return;
    setState(() {
      _loading = true;
      _searchError = null;
      _results = const [];
      _selected = null;
    });
    try {
      final results = await Future.wait(
        widget.searchSources.map((source) => source.search(query)),
      );
      if (!mounted) return;
      setState(() => _results = results.expand((items) => items).toList());
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _searchError = 'Search failed. Please try again. ($error)',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  double? _amountGrams() {
    final amount = double.tryParse(_amountController.text.trim());
    return amount != null && amount.isFinite && amount > 0 ? amount : null;
  }

  FoodLogEntry _scaledEntry(FoodSearchResult result, double grams) {
    double? scale(double? value) => value == null ? null : value * grams / 100;
    return FoodLogEntry(
      id: const Uuid().v4(),
      date: DateTime(
        widget.selectedDate.year,
        widget.selectedDate.month,
        widget.selectedDate.day,
      ),
      name: result.name,
      nutrition: NutritionValues(
        calories: scale(result.caloriesKcalPer100g),
        proteinG: scale(result.proteinGramsPer100g),
        fatG: scale(result.fatGramsPer100g),
        carbsG: scale(result.carbohydrateGramsPer100g),
        fiberG: scale(result.fiberGramsPer100g),
      ),
    );
  }

  void _save(FoodLogEntry entry) {
    final datedEntry = FoodLogEntry(
      id: entry.id,
      date: DateTime(
        widget.selectedDate.year,
        widget.selectedDate.month,
        widget.selectedDate.day,
      ),
      name: entry.name,
      nutrition: entry.nutrition,
    );
    try {
      widget.store.addFoodEntry(datedEntry);
      widget.onSaved?.call();
      if (mounted) Navigator.of(context).maybePop();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not save food: $error')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Log food')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Search foods')),
              ButtonSegment(value: 1, label: Text('Manual entry')),
            ],
            selected: {_tab},
            onSelectionChanged: (selection) =>
                setState(() => _tab = selection.first),
          ),
        ),
        Expanded(child: _tab == 0 ? _searchView() : _manualView()),
      ],
    ),
  );

  Widget _searchView() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      TextField(
        key: const Key('food-search-query'),
        controller: _queryController,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _search(),
        decoration: const InputDecoration(
          labelText: 'Search foods',
          hintText: 'Enter a food name',
        ),
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: _loading ? null : _search,
        child: const Text('Search'),
      ),
      const SizedBox(height: 12),
      if (widget.searchSources.isEmpty)
        const Text('No food search providers are configured.')
      else if (_loading)
        const Center(child: CircularProgressIndicator())
      else if (_searchError != null)
        Text(_searchError!, key: const Key('food-search-error'))
      else if (_results.isEmpty && _queryController.text.trim().isNotEmpty)
        const Text('No foods found.')
      else if (_selected != null)
        _selectedFood(_selected!)
      else
        ..._results.map(_resultTile),
    ],
  );

  Widget _resultTile(FoodSearchResult result) => Card(
    child: ListTile(
      title: Text(result.name),
      subtitle: Text(
        [
          if (result.brand != null) result.brand!,
          '${result.source} · nutrition per 100 g',
          if (result.servingBasis != null)
            'Provider serving: ${result.servingBasis}',
        ].join(' · '),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => setState(() {
        _selected = result;
        _amountController.text = '100';
      }),
    ),
  );

  Widget _selectedFood(FoodSearchResult result) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextButton.icon(
        onPressed: () => setState(() => _selected = null),
        icon: const Icon(Icons.arrow_back),
        label: const Text('Back to results'),
      ),
      Text(result.name, style: Theme.of(context).textTheme.titleLarge),
      const Text('Nutrition values are per 100 g; amount below is grams.'),
      TextField(
        key: const Key('food-amount'),
        controller: _amountController,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Amount (g)'),
      ),
      const SizedBox(height: 12),
      Text(
        _amountGrams() == null
            ? 'Enter an amount greater than zero.'
            : _nutritionSummary(result, _amountGrams()!),
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: _amountGrams() == null
            ? null
            : () => _save(_scaledEntry(result, _amountGrams()!)),
        child: const Text('Log food'),
      ),
    ],
  );

  String _nutritionSummary(FoodSearchResult result, double grams) {
    final values = <String>[];
    void add(String name, double? value, String unit) {
      if (value != null) {
        values.add('$name ${(value * grams / 100).toStringAsFixed(1)}$unit');
      }
    }

    add('Calories', result.caloriesKcalPer100g, ' kcal');
    add('Protein', result.proteinGramsPer100g, ' g');
    add('Fat', result.fatGramsPer100g, ' g');
    add('Carbs', result.carbohydrateGramsPer100g, ' g');
    add('Fiber', result.fiberGramsPer100g, ' g');
    return values.isEmpty ? 'Nutrition data unavailable.' : values.join(' · ');
  }

  Widget _manualView() => ManualFoodLogForm(onSubmit: _save);
}
