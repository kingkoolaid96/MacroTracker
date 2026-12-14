import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:uuid/uuid.dart';

import '../../../core/data/local_macro_store.dart';
import '../../../core/domain/daily_totals.dart';
import '../../food_search/food_search_sources.dart';
import '../../food_search/food_sources_controller.dart';
import '../../food_search/presentation/food_source_access_panel.dart';
import 'food_category_selector.dart';
import 'manual_food_log_form.dart';

/// Search provider foods or enter a food manually, then save to the local log.
class FoodLogScreen extends StatefulWidget {
  const FoodLogScreen({
    super.key,
    required this.store,
    required this.selectedDate,
    this.searchSources = const [],
    this.accessController,
    this.onSaved,
  });

  final LocalMacroStore store;
  final DateTime selectedDate;
  final List<FoodSearchSource> searchSources;
  final FoodSourcesController? accessController;
  final VoidCallback? onSaved;

  @override
  State<FoodLogScreen> createState() => _FoodLogScreenState();
}

class _FoodLogScreenState extends State<FoodLogScreen> {
  final _queryController = TextEditingController();
  final _amountController = TextEditingController(text: '100');
  int _tab = 0;
  bool _loading = false;
  int _searchGeneration = 0;
  String? _searchError;
  List<FoodSearchResult> _results = const [];
  FoodSearchResult? _selected;
  String? _manualCategoryId;
  String? _quickCategoryId;
  String? _searchCategoryId;
  bool _saving = false;
  bool _categorySaving = false;
  bool _quickCalories = false;
  bool _quickSaved = false;
  bool _manualHasDraft = false;
  bool _searchSaved = false;

  @override
  void dispose() {
    _queryController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    if (_saving || _categorySaving) return;
    final query = _queryController.text.trim();
    if (query.isEmpty ||
        (widget.accessController == null && widget.searchSources.isEmpty)) {
      return;
    }
    final generation = ++_searchGeneration;
    final selectedTab = _tab;
    setState(() {
      _loading = true;
      _searchSaved = false;
      _searchError = null;
      _results = const [];
      _selected = null;
    });
    try {
      final access = widget.accessController;
      final results = access == null
          ? (await Future.wait(
              widget.searchSources.map((source) => source.search(query)),
            )).expand((items) => items).toList()
          : await (selectedTab == 0
                ? access.searchOff(query)
                : access.searchUsda(query));
      if (!mounted || generation != _searchGeneration) return;
      setState(() => _results = results);
    } on FoodSourceAccessException catch (error) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() => _searchError = error.message);
    } on FoodSearchException catch (error) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() => _searchError = error.message);
    } catch (error) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() => _searchError = 'Search failed. Please try again.');
    } finally {
      if (mounted && generation == _searchGeneration) {
        setState(() => _loading = false);
      }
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

  Future<void> _save(
    FoodLogEntry entry, {
    required String? categoryId,
    bool quick = false,
    bool searched = false,
  }) async {
    if (_saving || _categorySaving) return;
    final preserveDraft =
        searched &&
        (_manualHasDraft || _manualCategoryId != null || _quickCalories);
    setState(() => _saving = true);
    final datedEntry = FoodLogEntry(
      id: entry.id,
      date: DateTime(
        widget.selectedDate.year,
        widget.selectedDate.month,
        widget.selectedDate.day,
      ),
      name: entry.name,
      nutrition: entry.nutrition,
      categoryId: categoryId,
    );
    try {
      await widget.store.addFoodEntry(datedEntry);
      if (!mounted) return;
      setState(() {
        _saving = false;
        if (!preserveDraft) _quickCalories = false;
        if (quick || preserveDraft) {
          if (quick) _quickSaved = true;
          if (preserveDraft) {
            _searchSaved = true;
            _searchGeneration++;
            _selected = null;
            _results = const [];
            _queryController.clear();
          }
          _tab = widget.accessController == null ? 1 : 2;
        }
      });
      if (quick || preserveDraft) {
        widget.onSaved?.call();
        return;
      }
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      widget.onSaved?.call();
      final navigator = Navigator.of(context);
      final route = ModalRoute.of(context);
      if (route != null && !route.isFirst && !route.isCurrent) {
        navigator.removeRoute(route);
      } else if (route?.isCurrent == true) {
        navigator.maybePop();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save food. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted && _saving) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving && !_categorySaving && !_quickCalories,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop && !_saving && !_categorySaving && _quickCalories) {
        final manualTab = widget.accessController == null ? 1 : 2;
        if (_tab == manualTab) {
          _closeQuickCalories();
        } else {
          _chooseSource(manualTab);
        }
      }
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Log food'),
        actions: [
          if (widget.accessController != null)
            IconButton(
              tooltip: 'Food source settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: _saving || _categorySaving ? null : _manageFoodSources,
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: widget.accessController != null
                ? Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        key: const Key('source-off'),
                        label: const Text('Open Food Facts'),
                        selected: _tab == 0,
                        onSelected: _saving || _categorySaving
                            ? null
                            : (_) => _chooseSource(0),
                      ),
                      ChoiceChip(
                        key: const Key('source-usda'),
                        label: const Text('USDA'),
                        selected: _tab == 1,
                        onSelected: _saving || _categorySaving
                            ? null
                            : (_) => _chooseSource(1),
                      ),
                      ChoiceChip(
                        key: const Key('source-manual'),
                        label: const Text('Manual entry'),
                        selected: _tab == 2,
                        onSelected: _saving || _categorySaving
                            ? null
                            : (_) => _chooseSource(2),
                      ),
                    ],
                  )
                : SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 0, label: Text('Search foods')),
                      ButtonSegment(value: 1, label: Text('Manual entry')),
                    ],
                    selected: {_tab},
                    onSelectionChanged: _saving || _categorySaving
                        ? null
                        : (selection) => _chooseSource(selection.first),
                  ),
          ),
          Expanded(
            child: IndexedStack(
              index: (widget.accessController != null ? _tab == 2 : _tab == 1)
                  ? 1
                  : 0,
              children: [_searchView(), _manualView()],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _searchView() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      if (widget.accessController != null) ...[
        if (_tab == 0 && widget.accessController!.offUsername == null)
          const Text('Sign in to Open Food Facts to search.'),
        if (_tab == 1 && !widget.accessController!.hasUsdaKey)
          const Text('Add your USDA API key to search.'),
        TextButton.icon(
          onPressed: _manageFoodSources,
          icon: const Icon(Icons.settings_outlined),
          label: const Text('Manage food sources'),
        ),
      ],
      TextField(
        key: const Key('food-search-query'),
        enabled: !_saving && !_categorySaving,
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
        onPressed: _loading || _saving || _categorySaving ? null : _search,
        child: const Text('Search'),
      ),
      const SizedBox(height: 12),
      if (widget.accessController == null && widget.searchSources.isEmpty)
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
    color: Theme.of(context).colorScheme.surfaceContainer,
    elevation: 0,
    margin: const EdgeInsets.symmetric(vertical: 4),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    clipBehavior: Clip.antiAlias,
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
      onTap: _saving || _categorySaving
          ? null
          : () => setState(() {
              _selected = result;
              _amountController.text = '100';
            }),
    ),
  );

  Widget _selectedFood(FoodSearchResult result) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextButton.icon(
        onPressed: _saving || _categorySaving
            ? null
            : () => setState(() => _selected = null),
        icon: const Icon(Icons.arrow_back),
        label: const Text('Back to results'),
      ),
      Text(result.name, style: Theme.of(context).textTheme.titleLarge),
      _categorySelector(
        selectedId: _searchCategoryId,
        onChanged: (id) => setState(() => _searchCategoryId = id),
      ),
      const Text('Nutrition values are per 100 g; amount below is grams.'),
      TextField(
        key: const Key('food-amount'),
        enabled: !_saving && !_categorySaving,
        controller: _amountController,
        onChanged: (_) => setState(() {}),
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
        onPressed: _saving || _categorySaving || _amountGrams() == null
            ? null
            : () => _save(
                _scaledEntry(result, _amountGrams()!),
                categoryId: _searchCategoryId,
                searched: true,
              ),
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

  Widget _categorySelector({
    required String? selectedId,
    required ValueChanged<String?> onChanged,
  }) => FoodCategorySelector(
    store: widget.store,
    date: widget.selectedDate,
    selectedId: selectedId,
    enabled: !_saving,
    canChange: () => !_saving && !_categorySaving,
    onChanged: onChanged,
    onBusyChanged: (busy) {
      if (mounted) setState(() => _categorySaving = busy);
    },
  );

  void _closeQuickCalories() {
    setState(() {
      _quickCalories = false;
      _tab = widget.accessController == null ? 1 : 2;
    });
  }

  Widget _manualView() => IndexedStack(
    index: _quickCalories ? 1 : 0,
    children: [
      ManualFoodLogForm(
        onSubmit: (entry) => _save(entry, categoryId: _manualCategoryId),
        onDraftChanged: (hasDraft) {
          if (_manualHasDraft != hasDraft) {
            setState(() => _manualHasDraft = hasDraft);
          }
        },
        categorySelector: _categorySelector(
          selectedId: _manualCategoryId,
          onChanged: (id) => setState(() => _manualCategoryId = id),
        ),
        isSaving: _saving || _categorySaving,
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              key: const Key('quick-add-calories'),
              onPressed: _saving || _categorySaving
                  ? null
                  : () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      setState(() {
                        _quickCategoryId = _manualCategoryId;
                        _quickCalories = true;
                        _quickSaved = false;
                      });
                    },
              icon: const Icon(Icons.add),
              label: const Text('Add calories'),
            ),
            if (_quickSaved) const Text('Calories added.'),
            if (_searchSaved) const Text('Food added.'),
          ],
        ),
      ),
      if (_quickCalories)
        _QuickCaloriesForm(
          searchSaved: _searchSaved,
          categorySelector: _categorySelector(
            selectedId: _quickCategoryId,
            onChanged: (id) => setState(() => _quickCategoryId = id),
          ),
          isSaving: _saving || _categorySaving,
          onCancel: _closeQuickCalories,
          onSubmit: (calories) => _save(
            FoodLogEntry(
              id: const Uuid().v4(),
              date: widget.selectedDate,
              name: 'Added calories',
              nutrition: NutritionValues(calories: calories),
            ),
            categoryId: _quickCategoryId,
            quick: true,
          ),
        ),
    ],
  );

  Future<void> _manageFoodSources() async {
    final controller = widget.accessController!;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('Food sources')),
          body: AnimatedBuilder(
            animation: controller,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (kIsWeb)
                  const Text(
                    'Open Food Facts sign-in requires the Android app; browser restrictions prevent session access. USDA keys are kept in memory only and cleared when the page reloads.',
                  ),
                if (!controller.credentialStorageAvailable)
                  const Text(
                    'Secure key storage is unavailable on this device or browser.',
                  ),
                FoodSourceAccessPanel(
                  offUsername: controller.offUsername,
                  usdaKeySet: controller.canRemoveUsdaKey,
                  usdaKeyUncertain: controller.usdaKeyUncertain,
                  onSignIn: (username, password) async {
                    if (kIsWeb) {
                      throw StateError(
                        'Open Food Facts sign-in requires Android.',
                      );
                    }
                    await controller.signInOff(username, password);
                  },
                  onSignOut: controller.signOutOff,
                  onSaveUsdaKey: controller.saveUsdaKey,
                  onClearUsdaKey: controller.clearUsdaKey,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted) _chooseSource(_tab);
  }

  void _chooseSource(int source) {
    if (_saving || _categorySaving) return;
    setState(() {
      _searchGeneration++;
      _tab = source;
      _loading = false;
      _results = const [];
      _selected = null;
      _searchError = null;
      _queryController.clear();
    });
  }
}

class _QuickCaloriesForm extends StatefulWidget {
  const _QuickCaloriesForm({
    required this.searchSaved,
    required this.categorySelector,
    required this.isSaving,
    required this.onCancel,
    required this.onSubmit,
  });
  final bool searchSaved;
  final Widget categorySelector;
  final bool isSaving;
  final VoidCallback onCancel;
  final ValueChanged<double> onSubmit;

  @override
  State<_QuickCaloriesForm> createState() => _QuickCaloriesFormState();
}

class _QuickCaloriesFormState extends State<_QuickCaloriesForm> {
  final _controller = TextEditingController();
  String? _error;
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text('Add calories', style: Theme.of(context).textTheme.titleLarge),
      if (widget.searchSaved) const Text('Food added.'),
      const Text('Log calories only; other nutrients will be unknown.'),
      widget.categorySelector,
      TextField(
        key: const Key('quick-calories-field'),
        controller: _controller,
        enabled: !widget.isSaving,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: 'Calories (kcal)',
          errorText: _error,
        ),
      ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 8,
        children: [
          TextButton(
            onPressed: widget.isSaving ? null : widget.onCancel,
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: widget.isSaving
                ? null
                : () {
                    final amount = double.tryParse(_controller.text.trim());
                    if (amount == null || !amount.isFinite || amount <= 0) {
                      setState(
                        () => _error = 'Enter a finite amount greater than 0.',
                      );
                      return;
                    }
                    widget.onSubmit(amount);
                  },
            child: const Text('Add'),
          ),
        ],
      ),
    ],
  );
}
