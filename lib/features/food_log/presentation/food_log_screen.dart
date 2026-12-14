import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb, listEquals;
import 'package:uuid/uuid.dart';

import '../../../core/data/local_macro_store.dart';
import '../../../core/domain/daily_totals.dart';
import '../../../core/format/numeric_policy.dart';
import '../../food_search/food_search_sources.dart';
import '../../food_search/food_sources_controller.dart';
import '../../food_search/presentation/food_source_access_panel.dart';
import '../domain/food_serving.dart';
import 'food_category_selector.dart';
import 'food_nutrition_card.dart';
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
  final _searchScroll = ScrollController();
  double? _resultsOffset;
  int _scrollGeneration = 0;
  final _amountController = TextEditingController(text: '100');
  final _equivalenceController = TextEditingController();
  bool _equivalenceConfirmed = false;
  bool _equivalenceClearedForUnit = false;
  final _customUnitController = TextEditingController();
  String _unit = 'g';
  FoodNutritionBasis? _basisChoice;
  FoodLogEntry? _localSelected;
  int get _manualTab => widget.accessController == null ? 1 : 2;
  int get _localTab => widget.accessController == null ? 2 : 3;
  int _tab = 0;
  bool _loading = false;
  bool _hasSearched = false;
  int _searchGeneration = 0;
  String? _searchError;
  List<FoodSearchResult> _results = const [];
  FoodSearchResult? _selected;
  String? _manualCategoryId;
  String? _quickCategoryId;
  String? _searchCategoryId;
  bool _saving = false;
  FoodLogEntry? _uncertainEntry;
  bool _savedAfterError = false;
  bool _pendingQuick = false;
  bool _pendingSearched = false;
  bool _pendingPreserveDraft = false;
  bool _closeAfterConfirmation = false;
  int _manualFormVersion = 0;
  bool get _saveBlocked => _uncertainEntry != null || _savedAfterError;
  bool _categorySaving = false;
  bool _categoryReady = false;
  bool _manualCategoryReady = false;
  bool _quickCategoryReady = false;
  bool _searchCategoryReady = false;
  bool get _activeCategoryReady =>
      _categoryReady &&
      (_tab == _manualTab
          ? (_quickCalories ? _quickCategoryReady : _manualCategoryReady)
          : _searchCategoryReady);
  bool _categoryLoadFailed = false;
  int _categoryGeneration = 0;
  bool _quickCalories = false;
  bool _quickSaved = false;
  bool _manualHasDraft = false;
  bool _searchSaved = false;

  @override
  void initState() {
    super.initState();
    widget.accessController?.addListener(_credentialsChanged);
    _initializeCategories();
  }

  Future<void> _initializeCategories() async {
    final generation = ++_categoryGeneration;
    _categoryReady = false;
    _categoryLoadFailed = false;
    try {
      await widget.store.ensureFoodCategoriesForDay(widget.selectedDate);
      widget.store.listFoodCategories(widget.selectedDate);
      if (!mounted || generation != _categoryGeneration) return;
      setState(() => _categoryReady = true);
    } catch (_) {
      if (!mounted || generation != _categoryGeneration) return;
      setState(() => _categoryLoadFailed = true);
    }
  }

  @override
  void didUpdateWidget(covariant FoodLogScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store ||
        DateUtils.dateOnly(oldWidget.selectedDate) !=
            DateUtils.dateOnly(widget.selectedDate)) {
      _manualCategoryReady = false;
      _quickCategoryReady = false;
      _searchCategoryReady = false;
      _initializeCategories();
    }
    if (oldWidget.accessController != widget.accessController) {
      oldWidget.accessController?.removeListener(_credentialsChanged);
      widget.accessController?.addListener(_credentialsChanged);
      _invalidateSearch();
    } else if (!listEquals(oldWidget.searchSources, widget.searchSources)) {
      _invalidateSearch();
    }
  }

  void _invalidateSearch() {
    _discardResultsOffset();
    _searchGeneration++;
    _loading = false;
    _results = const [];
    _selected = null;
    _localSelected = null;
    _searchError = null;
    _hasSearched = false;
  }

  void _credentialsChanged() {
    if (mounted) setState(_invalidateSearch);
  }

  @override
  void dispose() {
    widget.accessController?.removeListener(_credentialsChanged);
    _queryController.dispose();
    _searchScroll.dispose();
    _amountController.dispose();
    _equivalenceController.dispose();
    _customUnitController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    if (_saving || _categorySaving || _saveBlocked) return;
    final query = _queryController.text.trim();
    if (query.isEmpty ||
        (widget.accessController == null && widget.searchSources.isEmpty)) {
      return;
    }
    _discardResultsOffset();
    final generation = ++_searchGeneration;
    final selectedTab = _tab;
    setState(() {
      _loading = true;
      _hasSearched = true;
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
      setState(
        () => _results = results
            .map((result) => result.sanitized())
            .where((result) => result.hasUsableNutrition)
            .toList(growable: false),
      );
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

  double? _positive(String text) {
    final value = double.tryParse(text.trim());
    return value != null && value.isFinite && value > 0 ? value : null;
  }

  FoodServing? _serving() {
    final text = _amountController.text.trim();
    if (!(_unit == 'g' ? isWholeInput(text) : isTwoDecimalInput(text))) {
      return null;
    }
    final amount = _positive(text);
    if (amount == null) return null;
    const masses = {
      'g': MassUnit.gram,
      'kg': MassUnit.kilogram,
      'oz': MassUnit.ounce,
      'lb': MassUnit.pound,
    };
    const volumes = {
      'mL': VolumeUnit.milliliter,
      'L': VolumeUnit.liter,
      'US fl oz': VolumeUnit.usFluidOunce,
      'US cup': VolumeUnit.usCup,
      'US tbsp': VolumeUnit.usTablespoon,
      'US tsp': VolumeUnit.usTeaspoon,
    };
    if (masses.containsKey(_unit)) return MassServing(amount, masses[_unit]!);
    if (volumes.containsKey(_unit)) {
      return VolumeServing(amount, volumes[_unit]!);
    }
    return ItemServing(
      amount,
      _unit == 'custom' ? _customUnitController.text.trim() : _unit,
    );
  }

  FoodNutritionBasis? _basis(FoodSearchResult result) =>
      result.nutritionBasis == FoodNutritionBasis.unknown
      ? _basisChoice
      : result.nutritionBasis;

  NutritionValues? _nutrition(FoodSearchResult result) {
    final serving = _serving();
    final basis = _basis(result);
    final equivalenceText = _equivalenceController.text.trim();
    if (serving == null || basis == null) return null;
    final needsEquivalence = basis == FoodNutritionBasis.per100g
        ? serving is VolumeServing || serving is ItemServing
        : serving is MassServing || serving is ItemServing;
    if (needsEquivalence &&
        (!_equivalenceConfirmed || !isTwoDecimalInput(equivalenceText))) {
      return null;
    }
    final equivalence = needsEquivalence ? _positive(equivalenceText) : null;
    final values = NutritionValues(
      calories: result.caloriesKcalPer100g,
      proteinG: result.proteinGramsPer100g,
      fatG: result.fatGramsPer100g,
      carbsG: result.carbohydrateGramsPer100g,
      fiberG: result.fiberGramsPer100g,
    );
    if (basis == FoodNutritionBasis.per100g) {
      return nutritionForPer100Grams(
        values,
        serving,
        density: serving is VolumeServing && equivalence != null
            ? GramsPerMilliliter(equivalence, provenance: 'User entered')
            : null,
        itemEquivalence: serving is ItemServing && equivalence != null
            ? GramsPerItem(
                serving.name,
                equivalence,
                provenance: 'User entered',
              )
            : null,
      ).nutrition;
    }
    double? ml;
    switch (serving) {
      case VolumeServing():
        ml = serving.amount * _millilitersPerVolumeUnit(serving.unit);
      case MassServing():
        if (equivalence == null) return null;
        final grams = serving.amount * _gramsPerMassUnit(serving.unit);
        if (!grams.isFinite || grams <= 0) return null;
        ml = grams / equivalence;
      case ItemServing():
        if (serving.name.trim().isEmpty || equivalence == null) return null;
        ml = serving.amount * equivalence;
    }
    if (!ml.isFinite || ml <= 0) return null;
    return nutritionForPreviousPortion(
      values,
      PreviousPortion(ml / 100),
    ).nutrition;
  }

  FoodLogEntry _entry(
    String name,
    NutritionValues nutrition, {
    FoodServingSnapshot? serving,
  }) => FoodLogEntry(
    id: const Uuid().v4(),
    date: widget.selectedDate,
    name: name,
    nutrition: nutrition,
    serving: serving,
  );

  double _gramsPerMassUnit(MassUnit unit) => switch (unit) {
    MassUnit.gram => 1.0,
    MassUnit.kilogram => 1000.0,
    MassUnit.ounce => 28.349523125,
    MassUnit.pound => 453.59237,
  };

  double _millilitersPerVolumeUnit(VolumeUnit unit) => switch (unit) {
    VolumeUnit.milliliter => 1.0,
    VolumeUnit.liter => 1000.0,
    VolumeUnit.usFluidOunce => 29.5735295625,
    VolumeUnit.usCup => 236.5882365,
    VolumeUnit.usTablespoon => 14.78676478125,
    VolumeUnit.usTeaspoon => 4.92892159375,
  };

  FoodServingSnapshot _providerSnapshot(
    FoodSearchResult result,
    FoodServing serving,
  ) {
    final equivalence = _positive(_equivalenceController.text);
    final basis = _basis(result);
    final perUnit = switch (serving) {
      MassServing() => _gramsPerMassUnit(serving.unit),
      VolumeServing() =>
        basis == FoodNutritionBasis.per100g && equivalence != null
            ? _millilitersPerVolumeUnit(serving.unit) * equivalence
            : null,
      ItemServing() => basis == FoodNutritionBasis.per100g ? equivalence : null,
    };
    final usablePerUnit = perUnit != null && perUnit.isFinite && perUnit > 0
        ? perUnit
        : null;
    final userEquivalence = equivalence == null
        ? null
        : switch (serving) {
            VolumeServing() =>
              basis == FoodNutritionBasis.per100g
                  ? 'user-entered density: $equivalence g/mL'
                  : null,
            MassServing() =>
              basis == FoodNutritionBasis.per100ml
                  ? 'user-entered density: $equivalence g/mL'
                  : null,
            ItemServing() =>
              'user-entered $equivalence ${basis == FoodNutritionBasis.per100ml ? 'mL' : 'g'} per ${_unit == 'custom' ? _customUnitController.text.trim() : _unit}',
          };
    return FoodServingSnapshot(
      amount: serving.amount,
      unit: serving is ItemServing ? serving.name : _unit,
      gramsPerUnit: usablePerUnit,
      sourceLabel: userEquivalence == null
          ? result.source
          : '${result.source} · $userEquivalence',
    );
  }

  FoodServingSnapshot? _previousSnapshot(
    FoodLogEntry entry,
    double multiplier,
  ) {
    final original = entry.serving;
    if (original == null) return null;
    final scaled = original.amount * multiplier;
    if (!scaled.isFinite || scaled <= 0) return null;
    return FoodServingSnapshot(
      amount: scaled,
      unit: original.unit,
      gramsPerUnit: original.gramsPerUnit,
      sourceLabel: original.sourceLabel,
    );
  }

  // Format recognizable quantities only; leave opaque product identifiers and
  // all other provider text intact. The provider model remains untouched.
  String _providerServingLabel(String source) {
    final quantities = RegExp(
      r'(?<![A-Za-z0-9_./+\-])((?:\d+(?:\.\d+)?|\.\d+))(\s*)(g|grams?|kg|oz|lbs?|mL|liters?|litres?|fl\s+oz|cups?|tbsp|tsp|bars?|bottles?|packs?|slices?|each)\b',
      caseSensitive: false,
    );
    return source.replaceAllMapped(quantities, (match) {
      // A separated sign still makes this a signed/opaque token, not a
      // positive quantity. Preserve it rather than removing its meaning.
      if (RegExp(r'[+-]\s*$').hasMatch(source.substring(0, match.start))) {
        return match[0]!;
      }
      final value = double.tryParse(match[1]!);
      if (value == null || !value.isFinite) return match[0]!;
      final unit = match[3]!;
      final isGram =
          unit.toLowerCase() == 'g' ||
          unit.toLowerCase() == 'gram' ||
          unit.toLowerCase() == 'grams';
      return '${isGram ? formatWhole(value) : formatTwoDecimals(value)}${match[2]}$unit';
    });
  }

  String _previousLabel(FoodLogEntry entry) {
    final serving = entry.serving;
    if (serving == null) return 'Previous portion · amount unknown';
    final isGram = serving.unit == 'g';
    final shown = isGram
        ? formatWhole(serving.amount)
        : formatTwoDecimals(serving.amount);
    final editable = isGram
        ? editableWhole(serving.amount)
        : editableTwoDecimals(serving.amount);
    final truncated = double.tryParse(editable) != serving.amount;
    return 'Previous portion · $shown ${serving.unit}${truncated ? ', saved amount truncated' : ''}';
  }

  bool _categoryReorderAllowsFoodSubmission() {
    final status = widget.store.categoryReorderStatus.value;
    if (status == CategoryReorderStatus.idle) return true;
    final message = status == CategoryReorderStatus.pending
        ? 'A category reorder is in progress. Wait for it to finish, then retry saving.'
        : 'The category reorder needs verification. Use Retry verification, then retry saving.';
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    return false;
  }

  Future<void> _save(
    FoodLogEntry entry, {
    required String? categoryId,
    bool quick = false,
    bool searched = false,
  }) async {
    if (!_categoryReorderAllowsFoodSubmission()) return;
    if (_saving || _categorySaving || _saveBlocked || !_activeCategoryReady) {
      return;
    }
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
      serving: entry.serving,
    );
    try {
      await widget.store.addFoodEntry(datedEntry);
    } catch (_) {
      if (mounted) {
        setState(() {
          _uncertainEntry = datedEntry;
          _pendingQuick = quick;
          _pendingSearched = searched;
          _pendingPreserveDraft = preserveDraft;
          _saving = false;
        });
        await _checkSaveStatus();
      }
      return;
    }
    if (mounted) {
      await _finishSuccessfulSave(
        quick: quick,
        searched: searched,
        preserveDraft: preserveDraft,
        hadError: false,
      );
    }
  }

  Future<void> _finishSuccessfulSave({
    required bool quick,
    required bool searched,
    required bool preserveDraft,
    required bool hadError,
  }) async {
    final shouldClose = !quick && !preserveDraft;
    setState(() {
      _saving = false;
      _uncertainEntry = null;
      _savedAfterError = hadError;
      _closeAfterConfirmation = hadError && shouldClose;
      if (searched) {
        _searchGeneration++;
        _selected = null;
        _localSelected = null;
        _results = const [];
        _hasSearched = false;
        if (preserveDraft) _searchSaved = true;
      } else if (!quick) {
        _manualFormVersion++;
        _manualHasDraft = false;
        _manualCategoryId = null;
        _manualCategoryReady = false;
      }
      if (!preserveDraft) _quickCalories = false;
      if (quick) _quickSaved = true;
      if (quick || preserveDraft) _tab = _manualTab;
    });
    widget.onSaved?.call();
    if (!hadError && shouldClose) await _closeFoodRoute();
  }

  Future<void> _closeFoodRoute() async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    if (route != null && !route.isFirst && !route.isCurrent) {
      navigator.removeRoute(route);
    } else if (route?.isCurrent == true) {
      navigator.maybePop();
    }
  }

  Future<void> _dismissSaveConfirmation() async {
    final shouldClose = _closeAfterConfirmation;
    setState(() {
      _savedAfterError = false;
      _closeAfterConfirmation = false;
    });
    if (shouldClose) await _closeFoodRoute();
  }

  Future<void> _checkSaveStatus() async {
    final entry = _uncertainEntry;
    if (entry == null) return;
    bool found;
    try {
      found = widget.store.listFoodEntries().any((e) => e.id == entry.id);
    } catch (_) {
      // Keep the exact ID and prevent another write until readback succeeds.
      if (mounted) setState(() {});
      return;
    }
    if (!mounted) return;
    if (found) {
      await _finishSuccessfulSave(
        quick: _pendingQuick,
        searched: _pendingSearched,
        preserveDraft: _pendingPreserveDraft,
        hadError: true,
      );
    } else {
      setState(() => _uncertainEntry = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save food. Please try again.')),
      );
    }
  }

  void _queueSearchScroll(double offset) {
    final generation = ++_scrollGeneration;
    void restore(int attempts) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            generation != _scrollGeneration ||
            !_searchScroll.hasClients) {
          return;
        }
        final position = _searchScroll.position;
        final max = position.maxScrollExtent;
        _searchScroll.jumpTo(offset.clamp(position.minScrollExtent, max));
        // SliverList estimates its maximum extent until the destination is laid
        // out. Retry at the new viewport before treating that estimate as a clamp.
        if (offset > max && attempts > 0) {
          restore(attempts - 1);
          WidgetsBinding.instance.ensureVisualUpdate();
        }
      });
    }

    restore(6);
  }

  void _discardResultsOffset() {
    _resultsOffset = null;
    _queueSearchScroll(0);
  }

  void _rememberResultsOffset() {
    _resultsOffset = _searchScroll.hasClients ? _searchScroll.offset : 0;
    _queueSearchScroll(0);
  }

  void _returnToResults() {
    final offset = _resultsOffset ?? 0;
    _resultsOffset = null;
    setState(() {
      if (_tab == _localTab) {
        _localSelected = null;
      } else {
        _selected = null;
      }
    });
    _queueSearchScroll(offset);
  }

  bool get _showingSearchDetail => _tab == _localTab
      ? _localSelected != null
      : _tab != _manualTab && _selected != null;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop:
        !_saving &&
        !_categorySaving &&
        !_saveBlocked &&
        !_quickCalories &&
        !_showingSearchDetail,
    onPopInvokedWithResult: (didPop, result) {
      if (didPop || _saving || _categorySaving || _saveBlocked) return;
      if (_showingSearchDetail) {
        _returnToResults();
      } else if (_quickCalories) {
        final manualTab = _manualTab;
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
              onPressed: _saving || _categorySaving || _saveBlocked
                  ? null
                  : _manageFoodSources,
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: widget.accessController != null
                ? SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          key: const Key('source-off'),
                          label: const Text('Open Food Facts'),
                          selected: _tab == 0,
                          onSelected: _saving || _categorySaving || _saveBlocked
                              ? null
                              : (_) => _chooseSource(0),
                        ),
                        ChoiceChip(
                          key: const Key('source-usda'),
                          label: const Text('USDA'),
                          selected: _tab == 1,
                          onSelected: _saving || _categorySaving || _saveBlocked
                              ? null
                              : (_) => _chooseSource(1),
                        ),
                        ChoiceChip(
                          key: const Key('source-local'),
                          label: const Text('Local foods'),
                          selected: _tab == _localTab,
                          onSelected: _saving || _categorySaving || _saveBlocked
                              ? null
                              : (_) => _chooseSource(_localTab),
                        ),
                        ChoiceChip(
                          key: const Key('source-manual'),
                          label: const Text('Manual entry'),
                          selected: _tab == 2,
                          onSelected: _saving || _categorySaving || _saveBlocked
                              ? null
                              : (_) => _chooseSource(2),
                        ),
                      ],
                    ),
                  )
                : Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Search foods'),
                        selected: _tab == 0,
                        onSelected: _saving || _categorySaving || _saveBlocked
                            ? null
                            : (_) => _chooseSource(0),
                      ),
                      ChoiceChip(
                        key: const Key('source-local'),
                        label: const Text('Local foods'),
                        selected: _tab == _localTab,
                        onSelected: _saving || _categorySaving || _saveBlocked
                            ? null
                            : (_) => _chooseSource(_localTab),
                      ),
                      ChoiceChip(
                        key: const Key('source-manual'),
                        label: const Text('Manual entry'),
                        selected: _tab == _manualTab,
                        onSelected: _saving || _categorySaving || _saveBlocked
                            ? null
                            : (_) => _chooseSource(_manualTab),
                      ),
                    ],
                  ),
          ),
          if (_categoryLoadFailed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                children: [
                  const Text(
                    'Categories could not be loaded. Food cannot be saved until they are available.',
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _categoryLoadFailed = false;
                      });
                      _initializeCategories();
                    },
                    child: const Text('Retry category loading'),
                  ),
                ],
              ),
            ),
          if (_saveBlocked)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                children: [
                  Text(
                    _uncertainEntry != null
                        ? 'Food save could not be verified. Check storage before logging another food.'
                        : 'Food was saved, but storage reported an error. This food is already in your diary.',
                  ),
                  TextButton(
                    onPressed: _saving
                        ? null
                        : _uncertainEntry != null
                        ? _checkSaveStatus
                        : _dismissSaveConfirmation,
                    child: Text(
                      _uncertainEntry != null
                          ? 'Check save status'
                          : 'Dismiss confirmation',
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: IndexedStack(
              index: _tab == _manualTab ? 1 : 0,
              children: [_searchView(), _manualView()],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _searchView() => ListView(
    controller: _searchScroll,
    padding: const EdgeInsets.all(16),
    children: [
      if (widget.accessController != null && _tab != _localTab) ...[
        if (_tab == 0 && widget.accessController!.offUsername == null)
          const Text('Sign in to Open Food Facts to search.'),
        if (_tab == 1 && !widget.accessController!.hasUsdaKey)
          const Text('Add your USDA API key to search.'),
        TextButton.icon(
          onPressed: _saving || _categorySaving || _saveBlocked
              ? null
              : _manageFoodSources,
          icon: const Icon(Icons.settings_outlined),
          label: const Text('Manage food sources'),
        ),
      ],
      TextField(
        key: const Key('food-search-query'),
        enabled: !_saving && !_categorySaving && !_saveBlocked,
        controller: _queryController,
        onChanged: (_) => setState(_invalidateSearch),
        textInputAction: TextInputAction.search,
        onSubmitted: (_) {
          if (_tab != _localTab) _search();
        },
        decoration: const InputDecoration(
          labelText: 'Search foods',
          hintText: 'Enter a food name',
        ),
      ),
      const SizedBox(height: 12),
      if (_tab != _localTab)
        FilledButton(
          onPressed: _loading || _saving || _categorySaving || _saveBlocked
              ? null
              : _search,
          child: const Text('Search'),
        ),
      const SizedBox(height: 12),
      if (_tab == _localTab)
        ..._localView()
      else if (widget.accessController == null && widget.searchSources.isEmpty)
        const Text('No food search providers are configured.')
      else if (_loading)
        const Center(child: CircularProgressIndicator())
      else if (_searchError != null)
        Text(_searchError!, key: const Key('food-search-error'))
      else if (_results.isEmpty && _hasSearched)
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
          '${result.source} · ${switch (result.nutritionBasis) {
            FoodNutritionBasis.per100g => 'nutrition per 100 g',
            FoodNutritionBasis.per100ml => 'nutrition per 100 mL',
            FoodNutritionBasis.unknown => 'nutrition basis unknown',
          }}',
          if (result.servingBasis != null)
            'Provider serving: ${_providerServingLabel(result.servingBasis!)}',
        ].join(' · '),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: _saving || _categorySaving || _saveBlocked
          ? null
          : () => setState(() {
              _rememberResultsOffset();
              _selected = result;
              _searchCategoryReady = false;
              _basisChoice = null;
              _unit = 'g';
              _equivalenceController.clear();
              _customUnitController.clear();
              _amountController.text = '100';
            }),
    ),
  );

  double? _validNutrient(double? value) =>
      value != null && value.isFinite && value >= 0 ? value : null;

  NutritionValues _sanitizedLocalNutrition(NutritionValues values) =>
      NutritionValues(
        calories: _validNutrient(values.calories),
        fiberG: _validNutrient(values.fiberG),
        proteinG: _validNutrient(values.proteinG),
        fatG: _validNutrient(values.fatG),
        carbsG: _validNutrient(values.carbsG),
      );

  bool _hasLocalNutrition(NutritionValues values) => [
    values.calories,
    values.fiberG,
    values.proteinG,
    values.fatG,
    values.carbsG,
  ].any((value) => _validNutrient(value) != null);

  FoodLogEntry _sanitizedLocalEntry(FoodLogEntry entry) => FoodLogEntry(
    id: entry.id,
    date: entry.date,
    name: entry.name,
    nutrition: _sanitizedLocalNutrition(entry.nutrition),
    categoryId: entry.categoryId,
    serving: entry.serving,
  );

  List<Widget> _localView() {
    if (_localSelected != null) return [_selectedLocal(_localSelected!)];
    final query = _queryController.text.trim().toLowerCase();
    final entries = widget.store
        .listFoodEntries()
        .reversed
        .where(
          (e) =>
              e.name.toLowerCase().contains(query) &&
              _hasLocalNutrition(e.nutrition),
        )
        .toList();
    // Sort by calendar day; preserve reverse insertion order within a day.
    final ordered = entries.asMap().entries.toList()
      ..sort((a, b) {
        final day = b.value.date.compareTo(a.value.date);
        return day != 0 ? day : a.key.compareTo(b.key);
      });
    final sortedEntries = ordered.map((e) => e.value).toList();
    if (entries.isEmpty) return [const Text('No saved portions found.')];
    return sortedEntries
        .map(
          (entry) => Card(
            child: ListTile(
              title: Text(entry.name),
              subtitle: Text(_previousLabel(entry)),
              onTap: _saving || _categorySaving || _saveBlocked
                  ? null
                  : () => setState(() {
                      _rememberResultsOffset();
                      _localSelected = _sanitizedLocalEntry(entry);
                      _searchCategoryReady = false;
                      _amountController.text = '1';
                    }),
            ),
          ),
        )
        .toList();
  }

  Widget _selectedLocal(FoodLogEntry entry) {
    final text = _amountController.text.trim();
    final amount = isTwoDecimalInput(text) ? _positive(text) : null;
    final nutrition = amount == null
        ? null
        : nutritionForPreviousPortion(
            entry.nutrition,
            PreviousPortion(amount),
          ).nutrition;
    final snapshot = amount == null ? null : _previousSnapshot(entry, amount);
    final validSnapshot = entry.serving == null || snapshot != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextButton.icon(
          onPressed: _saving || _categorySaving || _saveBlocked
              ? null
              : _returnToResults,
          icon: const Icon(Icons.arrow_back),
          label: const Text('Back to results'),
        ),
        Text(entry.name, style: Theme.of(context).textTheme.titleLarge),
        Text(_previousLabel(entry)),
        const SizedBox(height: 24),
        _categorySelector(
          role: 'search',
          selectedId: _searchCategoryId,
          onChanged: (id) => setState(() => _searchCategoryId = id),
        ),
        const SizedBox(height: 12),
        if (MediaQuery.textScalerOf(context).scale(1) >= 1.3) ...[
          Text(
            'Number of previous portions',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 8),
        ],
        Semantics(
          label: MediaQuery.textScalerOf(context).scale(1) >= 1.3
              ? 'Number of previous portions'
              : null,
          child: TextField(
            key: const Key('food-amount'),
            controller: _amountController,
            enabled: !_saving && !_categorySaving && !_saveBlocked,
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: MediaQuery.textScalerOf(context).scale(1) >= 1.3
                  ? null
                  : 'Number of previous portions',
            ),
          ),
        ),
        if (nutrition == null)
          const Text(
            'Enter an amount greater than zero with at most 2 decimal places.',
          )
        else
          FoodNutritionCard(
            amount: amount,
            unit: 'previous portion',
            previousPortion: true,
            nutrition: nutrition,
          ),
        FilledButton(
          onPressed:
              nutrition == null ||
                  !validSnapshot ||
                  !_activeCategoryReady ||
                  _saving ||
                  _categorySaving ||
                  _saveBlocked
              ? null
              : () => _save(
                  _entry(entry.name, nutrition, serving: snapshot),
                  categoryId: _searchCategoryId,
                  searched: true,
                ),
          child: const Text('Log food'),
        ),
      ],
    );
  }

  Widget _selectedFood(FoodSearchResult result) {
    final serving = _serving();
    final nutrition = _nutrition(result);
    final basis = _basis(result);
    final isVolume = const [
      'mL',
      'L',
      'US fl oz',
      'US cup',
      'US tbsp',
      'US tsp',
    ].contains(_unit);
    final isItem = !isVolume && !const ['g', 'kg', 'oz', 'lb'].contains(_unit);
    final needsEquivalence = basis == FoodNutritionBasis.per100g
        ? isVolume || isItem
        : basis == FoodNutritionBasis.per100ml && (!isVolume || isItem);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextButton.icon(
          onPressed: _saving || _categorySaving || _saveBlocked
              ? null
              : _returnToResults,
          icon: const Icon(Icons.arrow_back),
          label: const Text('Back to results'),
        ),
        Text(result.name, style: Theme.of(context).textTheme.titleLarge),
        _categorySelector(
          role: 'search',
          selectedId: _searchCategoryId,
          onChanged: (id) => setState(() => _searchCategoryId = id),
        ),
        if (result.nutritionBasis == FoodNutritionBasis.unknown)
          DropdownButtonFormField<FoodNutritionBasis>(
            key: const Key('food-basis'),
            initialValue: _basisChoice,
            decoration: const InputDecoration(
              labelText: 'Choose nutrition basis',
            ),
            items: const [
              DropdownMenuItem(
                value: FoodNutritionBasis.per100g,
                child: Text('Nutrition values per 100 g'),
              ),
              DropdownMenuItem(
                value: FoodNutritionBasis.per100ml,
                child: Text('Nutrition values per 100 mL'),
              ),
            ],
            onChanged: _saving || _categorySaving || _saveBlocked
                ? null
                : (value) => setState(() {
                    _basisChoice = value;
                    _equivalenceController.clear();
                  }),
          )
        else
          Text(
            'Provider nutrition values per ${basis == FoodNutritionBasis.per100ml ? '100 mL' : '100 g'}. Values below reflect your amount.',
          ),
        if (result.servingBasis != null)
          Text(
            'Provider serving: ${_providerServingLabel(result.servingBasis!)}',
          ),
        TextField(
          key: const Key('food-amount'),
          enabled: !_saving && !_categorySaving && !_saveBlocked,
          controller: _amountController,
          onChanged: (_) => setState(() {}),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Amount'),
        ),
        DropdownButtonFormField<String>(
          key: const Key('food-unit'),
          initialValue: _unit,
          decoration: const InputDecoration(labelText: 'Unit'),
          items:
              const [
                    'g',
                    'kg',
                    'oz',
                    'lb',
                    'mL',
                    'L',
                    'US fl oz',
                    'US cup',
                    'US tbsp',
                    'US tsp',
                    'each',
                    'bottle',
                    'pack',
                    'slice',
                    'custom',
                  ]
                  .map(
                    (unit) => DropdownMenuItem(value: unit, child: Text(unit)),
                  )
                  .toList(),
          onChanged: _saving || _categorySaving || _saveBlocked
              ? null
              : (unit) => setState(() {
                  if (unit != _unit) {
                    _equivalenceClearedForUnit =
                        _equivalenceController.text.isNotEmpty;
                    _equivalenceController.clear();
                    _equivalenceConfirmed = false;
                    _unit = unit!;
                  }
                }),
        ),
        if (_unit == 'custom')
          TextField(
            key: const Key('food-custom-unit'),
            controller: _customUnitController,
            enabled: !_saving && !_categorySaving && !_saveBlocked,
            onChanged: (_) => setState(() {
              _equivalenceController.clear();
            }),
            decoration: const InputDecoration(labelText: 'Custom serving name'),
          ),
        if (needsEquivalence)
          TextField(
            key: const Key('food-equivalence'),
            controller: _equivalenceController,
            enabled: !_saving && !_categorySaving && !_saveBlocked,
            onChanged: (_) => setState(() {
              _equivalenceConfirmed = true;
              _equivalenceClearedForUnit = false;
            }),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: isItem
                  ? '${basis == FoodNutritionBasis.per100ml ? 'mL' : 'Grams'} per 1 ${_unit == 'custom' ? _customUnitController.text.trim() : _unit}'
                  : 'Grams per 1 mL',
              helperText: _equivalenceClearedForUnit
                  ? 'Unit changed; re-enter the food-specific equivalence.'
                  : 'Enter the food-specific value from a label or measurement.',
            ),
          ),
        const SizedBox(height: 12),
        if (serving == null)
          Text(
            _unit == 'g'
                ? 'Enter a whole-number amount greater than zero.'
                : 'Enter an amount greater than zero with at most 2 decimal places.',
          )
        else if (basis == null)
          const Text('Choose the nutrition basis before logging.')
        else if (nutrition == null)
          const Text(
            'Enter the food-specific equivalence greater than zero with at most 2 decimal places.',
          )
        else
          FoodNutritionCard(
            amount: serving.amount,
            unit: _unit == 'custom' ? _customUnitController.text.trim() : _unit,
            nutrition: nutrition,
          ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed:
              nutrition == null ||
                  !_activeCategoryReady ||
                  _saving ||
                  _categorySaving ||
                  _saveBlocked
              ? null
              : () => _save(
                  _entry(
                    result.name,
                    nutrition,
                    serving: _providerSnapshot(result, serving!),
                  ),
                  categoryId: _searchCategoryId,
                  searched: true,
                ),
          child: const Text('Log food'),
        ),
      ],
    );
  }

  Widget _categorySelector({
    required String role,
    required String? selectedId,
    required ValueChanged<String?> onChanged,
  }) => FoodCategorySelector(
    store: widget.store,
    date: widget.selectedDate,
    selectedId: selectedId,
    enabled: !_saving && !_saveBlocked,
    canChange: () => !_saving && !_categorySaving && !_saveBlocked,
    onChanged: onChanged,
    onAvailabilityChanged: (available) {
      if (!mounted) return;
      final previous = switch (role) {
        'manual' => _manualCategoryReady,
        'quick' => _quickCategoryReady,
        _ => _searchCategoryReady,
      };
      if (previous == available) return;
      setState(() {
        switch (role) {
          case 'manual':
            _manualCategoryReady = available;
          case 'quick':
            _quickCategoryReady = available;
          default:
            _searchCategoryReady = available;
        }
      });
    },
    onBusyChanged: (busy) {
      if (mounted) setState(() => _categorySaving = busy);
    },
  );

  void _closeQuickCalories() {
    setState(() {
      _quickCalories = false;
      _tab = _manualTab;
    });
  }

  Widget _manualView() => IndexedStack(
    index: _quickCalories ? 1 : 0,
    children: [
      ManualFoodLogForm(
        key: ValueKey(_manualFormVersion),
        onSubmit: (entry) => _save(entry, categoryId: _manualCategoryId),
        onDraftChanged: (hasDraft) {
          if (_manualHasDraft != hasDraft) {
            setState(() => _manualHasDraft = hasDraft);
          }
        },
        categorySelector: _categorySelector(
          role: 'manual',
          selectedId: _manualCategoryId,
          onChanged: (id) => setState(() => _manualCategoryId = id),
        ),
        isSaving:
            _saving || _categorySaving || _saveBlocked || !_activeCategoryReady,
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              key: const Key('quick-add-calories'),
              onPressed: _saving || _categorySaving || _saveBlocked
                  ? null
                  : () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      setState(() {
                        _quickCategoryId = _manualCategoryId;
                        _quickCategoryReady = false;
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
            role: 'quick',
            selectedId: _quickCategoryId,
            onChanged: (id) => setState(() => _quickCategoryId = id),
          ),
          isSaving:
              _saving ||
              _categorySaving ||
              _saveBlocked ||
              !_activeCategoryReady,
          onCancel: _closeQuickCalories,
          onSubmit: (calories) {
            if (!_categoryReorderAllowsFoodSubmission()) return;
            _save(
              FoodLogEntry(
                id: const Uuid().v4(),
                date: widget.selectedDate,
                name: 'Added calories',
                nutrition: NutritionValues(calories: calories),
              ),
              categoryId: _quickCategoryId,
              quick: true,
            );
          },
        ),
    ],
  );

  Future<void> _manageFoodSources() async {
    if (_saving || _categorySaving || _saveBlocked) return;
    final controller = widget.accessController!;
    setState(_invalidateSearch);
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
    if (mounted) setState(() {});
  }

  void _chooseSource(int source) {
    if (_saving || _categorySaving || _saveBlocked || source == _tab) return;
    setState(() {
      _invalidateSearch();
      _tab = source;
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
                    if (!isWholeInput(_controller.text.trim())) {
                      setState(
                        () => _error =
                            'Enter a whole number (no decimal places).',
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
