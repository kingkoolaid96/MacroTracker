import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/app.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/app_settings.dart';
import 'package:macro_tracker/core/theme/app_theme.dart';
import 'package:macro_tracker/features/app_updates/presentation/app_update_ui.dart';
import 'package:macro_tracker/features/weight/data/weight_entry_store.dart';

void main() {
  late _MemoryBox box;
  late _MemoryBox weights;
  setUp(() {
    box = _MemoryBox();
    weights = _MemoryBox();
  });

  test('real Hive persists appearance without changing nutrition', () async {
    final dir = await Directory.systemTemp.createTemp('appearance-test-');
    Hive.init(dir.path);
    var real = await Hive.openBox<String>('appearance');
    try {
      final store = LocalMacroStore(real);
      store.saveSettings(AppSettings().withCalorieGoal(1900));
      await real.flush();
      final nutrition = real.get('settings');
      await store.saveForestDusk(true);
      expect(real.get('settings'), nutrition);
      store.saveSettings(store.loadSettings()!.withCalorieGoal(2000));
      await real.flush();
      await real.close();
      real = await Hive.openBox<String>('appearance');
      expect(LocalMacroStore(real).loadForestDusk(), isTrue);
      expect(LocalMacroStore(real).loadSettings()!.calorieGoal, 2000);
    } finally {
      await real.close();
      await dir.delete(recursive: true);
    }
  });

  test('real Hive compaction strategy error follows committed put', () async {
    final dir = await Directory.systemTemp.createTemp('appearance-compact-');
    Hive.init(dir.path);
    var box = await Hive.openBox<String>(
      'compact',
      compactionStrategy: (_, _) =>
          throw StateError('compaction strategy failed'),
    );
    try {
      final store = LocalMacroStore(box);
      await expectLater(store.saveForestDusk(true), throwsStateError);
      expect(store.loadForestDusk(), isTrue);
      await box.close();
      box = await Hive.openBox<String>('compact');
      expect(LocalMacroStore(box).loadForestDusk(), isTrue);
    } finally {
      await box.close();
      await dir.delete(recursive: true);
    }
  });

  testWidgets(
    'selection changes theme, survives reopen, preserves preferences and navigation',
    (tester) async {
      final store = LocalMacroStore(box);
      store.saveSettings(AppSettings().withCalorieGoal(1900));
      final original = box.get('settings');
      Widget app(LocalMacroStore s) => MacroTrackerApp(
        macroStore: s,
        weightStore: WeightEntryStore(weights),
        searchSources: const [],
      );
      await tester.pumpWidget(app(store));
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      final date = tester
          .widget<Text>(
            find
                .descendant(
                  of: find.byType(TextButton).first,
                  matching: find.byType(Text),
                )
                .first,
          )
          .data;
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Forest Dusk'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(
        Theme.of(
          tester.element(find.text('Forest Dusk')),
        ).extension<SolarPalette>()!.sky,
        SolarPalette.forestDusk.sky,
      );
      expect(box.get('settings'), original);
      store.saveSettings(store.loadSettings()!.withCalorieGoal(2000));
      expect(store.loadForestDusk(), isTrue);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text(date!), findsOneWidget);
      final dateSurface = tester.widget<Container>(
        find.byKey(const Key('home-date-surface')),
      );
      final gradient =
          (dateSurface.decoration! as BoxDecoration).gradient!
              as LinearGradient;
      expect(gradient.colors, [
        SolarPalette.forestDusk.twilight,
        SolarPalette.forestDusk.card,
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(LocalMacroStore(box).loadForestDusk(), isTrue);
      expect(LocalMacroStore(box).loadSettings()!.calorieGoal, 2000);
      await tester.pumpWidget(app(LocalMacroStore(box)));
      expect(
        Theme.of(
          tester.element(find.text('Home')),
        ).extension<SolarPalette>()!.sky,
        SolarPalette.forestDusk.sky,
      );
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nighttime Solarpunk'));
      await tester.pumpAndSettle();
      expect(LocalMacroStore(box).loadForestDusk(), isFalse);
      expect(
        Theme.of(
          tester.element(find.text('Nighttime Solarpunk')),
        ).extension<SolarPalette>()!.sky,
        SolarPalette.nighttime.sky,
      );
    },
  );

  test('unknown value falls back without rewriting', () async {
    await box.put('appearance', 'futurePalette');
    expect(LocalMacroStore(box).loadForestDusk(), isFalse);
    expect(box.get('appearance'), 'futurePalette');
  });

  testWidgets('failed and pending writes keep selection and theme consistent', (
    tester,
  ) async {
    final store = _DelayedStore(box);
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: store,
        weightStore: WeightEntryStore(weights),
        searchSources: const [],
      ),
    );
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forest Dusk'));
    await tester.pump();
    expect(
      tester
          .widget<RadioListTile<bool>>(
            find.widgetWithText(RadioListTile<bool>, 'Forest Dusk'),
          )
          .enabled,
      isFalse,
    );
    expect(
      Theme.of(
        tester.element(find.text('Forest Dusk')),
      ).extension<SolarPalette>()!.sky,
      SolarPalette.nighttime.sky,
    );
    store.gate.completeError(StateError('disk failed'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not save appearance. Please try again.'),
      findsOneWidget,
    );
    expect(store.loadForestDusk(), isFalse);
    expect(
      Theme.of(
        tester.element(find.text('Forest Dusk')),
      ).extension<SolarPalette>()!.sky,
      SolarPalette.nighttime.sky,
    );
  });

  testWidgets('write error after commit reconciles theme and selection', (
    tester,
  ) async {
    final box = _CommitThenFailBox();
    final store = LocalMacroStore(box);
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: store,
        weightStore: WeightEntryStore(weights),
        searchSources: const [],
      ),
    );
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forest Dusk'));
    await tester.pumpAndSettle();
    expect(store.loadForestDusk(), isTrue);
    expect(
      Theme.of(
        tester.element(find.text('Forest Dusk')),
      ).extension<SolarPalette>()!.sky,
      SolarPalette.forestDusk.sky,
    );
    expect(
      tester.widget<RadioGroup<bool>>(find.byType(RadioGroup<bool>)).groupValue,
      isTrue,
    );
    expect(find.textContaining('error'), findsOneWidget);
  });

  testWidgets(
    'unreadable readback reports uncertainty and blocks further changes',
    (tester) async {
      final box = _UnreadableAfterWriteBox();
      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: LocalMacroStore(box),
          weightStore: WeightEntryStore(weights),
          searchSources: const [],
        ),
      );
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Forest Dusk'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Appearance could not be verified. Restart the app to reload it.',
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<RadioListTile<bool>>(
              find.widgetWithText(RadioListTile<bool>, 'Forest Dusk'),
            )
            .enabled,
        isFalse,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Appearance could not be verified. Restart the app to reload it.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('background update announces once when home resumes', (
    tester,
  ) async {
    final gateway = _SlowGateway();
    final controller = UpdateController(gateway);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: LocalMacroStore(box),
        weightStore: WeightEntryStore(weights),
        searchSources: const [],
        updateController: controller,
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    gateway.result.complete(
      const UpdateCandidate(
        versionCode: 42,
        url: 'https://example.com/a',
        sha256: 'x',
        sizeBytes: 1,
      ),
    );
    await tester.pump();
    expect(find.text('An app update is available.'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app-update-available')), findsOneWidget);
    expect(find.text('An app update is available.'), findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss update announcement'));
    await tester.pumpAndSettle();
    expect(find.text('An app update is available.'), findsNothing);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('An app update is available.'), findsNothing);
  });

  testWidgets(
    'another snackbar does not cause stale off-route update or lose it',
    (tester) async {
      final gateway = _SlowGateway();
      final controller = UpdateController(gateway);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: LocalMacroStore(box),
          weightStore: WeightEntryStore(weights),
          searchSources: const [],
          updateController: controller,
        ),
      );
      await tester.pump();
      final messenger = ScaffoldMessenger.of(tester.element(find.text('Home')));
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Important message'),
          duration: Duration(minutes: 1),
        ),
      );
      await tester.pumpAndSettle();
      gateway.result.complete(
        const UpdateCandidate(
          versionCode: 42,
          url: 'https://example.com/a',
          sha256: 'x',
          sizeBytes: 1,
        ),
      );
      await tester.pump();
      expect(find.text('Important message'), findsOneWidget);
      final announcedOnHome = find
          .text('An app update is available.')
          .evaluate()
          .isNotEmpty;
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      messenger.removeCurrentSnackBar();
      await tester.pumpAndSettle();
      expect(find.text('An app update is available.'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      if (!announcedOnHome) {
        expect(find.text('An app update is available.'), findsOneWidget);
      }
    },
  );

  testWidgets(
    'update notice coexists with important snackbar and View opens updater',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final gateway = _SlowGateway();
      final controller = UpdateController(gateway);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: LocalMacroStore(box),
          weightStore: WeightEntryStore(weights),
          searchSources: const [],
          updateController: controller,
        ),
      );
      await tester.pump();
      final messenger = ScaffoldMessenger.of(tester.element(find.text('Home')));
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Important message'),
          duration: Duration(minutes: 1),
        ),
      );
      await tester.pumpAndSettle();
      gateway.result.complete(
        const UpdateCandidate(
          versionCode: 42,
          url: 'https://example.com/a',
          sha256: 'x',
          sizeBytes: 1,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Important message'), findsOneWidget);
      expect(find.text('An app update is available.'), findsOneWidget);
      await tester.tap(find.text('View'));
      await tester.pumpAndSettle();
      expect(find.text('Build 42'), findsOneWidget);
      expect(find.text('Important message'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('replacement prechecked controller announces candidate once', (
    tester,
  ) async {
    final first = UpdateController(_SlowGateway());
    final second = UpdateController(_Gateway());
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await second.check();
    Widget app(UpdateController c) => MacroTrackerApp(
      macroStore: LocalMacroStore(box),
      weightStore: WeightEntryStore(weights),
      searchSources: const [],
      updateController: c,
    );
    await tester.pumpWidget(app(first));
    await tester.pumpAndSettle();
    await tester.pumpWidget(app(second));
    await tester.pumpAndSettle();
    expect(find.text('An app update is available.'), findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss update announcement'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('An app update is available.'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await second.check();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'same version is not announced twice after controller replacement',
    (tester) async {
      final first = UpdateController(_VersionGateway(42));
      final same = UpdateController(_VersionGateway(42));
      final newer = UpdateController(_VersionGateway(43));
      addTearDown(first.dispose);
      addTearDown(same.dispose);
      addTearDown(newer.dispose);
      await first.check();
      await same.check();
      await newer.check();
      Widget app(UpdateController c) => MacroTrackerApp(
        macroStore: LocalMacroStore(box),
        weightStore: WeightEntryStore(weights),
        searchSources: const [],
        updateController: c,
      );
      await tester.pumpWidget(app(first));
      await tester.pumpAndSettle();
      expect(find.text('An app update is available.'), findsOneWidget);
      await tester.pumpWidget(app(same));
      await tester.pumpAndSettle();
      expect(find.text('An app update is available.'), findsOneWidget);
      await tester.tap(find.byTooltip('Dismiss update announcement'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(app(first));
      await tester.pumpAndSettle();
      expect(find.text('An app update is available.'), findsNothing);
      await tester.pumpWidget(app(newer));
      await tester.pumpAndSettle();
      expect(find.text('An app update is available.'), findsOneWidget);
    },
  );

  testWidgets('pending update waits until settings pop transition completes', (
    tester,
  ) async {
    final gateway = _SlowGateway();
    final controller = UpdateController(gateway);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: LocalMacroStore(box),
        weightStore: WeightEntryStore(weights),
        searchSources: const [],
        updateController: controller,
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    gateway.result.complete(
      const UpdateCandidate(
        versionCode: 42,
        url: 'https://example.com/a',
        sha256: 'x',
        sizeBytes: 1,
      ),
    );
    await tester.pump();
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('An app update is available.'), findsNothing);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('An app update is available.'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('An app update is available.'), findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss update announcement'));
    await tester.pumpAndSettle();
    expect(find.text('An app update is available.'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('disposed home does not announce a late update', (tester) async {
    final gateway = _SlowGateway();
    final controller = UpdateController(gateway);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: LocalMacroStore(box),
        weightStore: WeightEntryStore(weights),
        searchSources: const [],
        updateController: controller,
      ),
    );
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    gateway.result.complete(
      const UpdateCandidate(
        versionCode: 42,
        url: 'https://example.com/a',
        sha256: 'x',
        sizeBytes: 1,
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('An app update is available.'), findsNothing);
  });

  testWidgets('startup update badge and announcement survive settings route', (
    tester,
  ) async {
    final gateway = _Gateway();
    final controller = UpdateController(gateway);
    final box = _MemoryBox();
    await LocalMacroStore(box).saveForestDusk(true);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: LocalMacroStore(box),
        weightStore: WeightEntryStore(weights),
        searchSources: const [],
        updateController: controller,
      ),
    );
    await tester.pumpAndSettle();
    expect(gateway.checks, 1);
    expect(find.byKey(const Key('app-update-available')), findsOneWidget);
    expect(find.text('An app update is available.'), findsOneWidget);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('App updates'));
    await tester.pumpAndSettle();
    expect(find.text('Update available'), findsOneWidget);
    final surface = tester.widget<Container>(
      find.byKey(const Key('update-status-surface')),
    );
    final decoration = surface.decoration! as BoxDecoration;
    expect(decoration.color, SolarPalette.forestDusk.card);
    expect(
      (decoration.border! as Border).top.color,
      SolarPalette.forestDusk.border,
    );
  });
}

class _MemoryBox implements Box<String> {
  final valuesByKey = <dynamic, String>{};
  @override
  String? get(dynamic key, {String? defaultValue}) =>
      valuesByKey[key] ?? defaultValue;
  @override
  Future<void> put(dynamic key, String value) async {
    valuesByKey[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnreadableAfterWriteBox extends _MemoryBox {
  bool unreadable = false;
  @override
  String? get(dynamic key, {String? defaultValue}) {
    if (key == 'appearance' && unreadable) throw StateError('read failed');
    return super.get(key, defaultValue: defaultValue);
  }

  @override
  Future<void> put(dynamic key, String value) async {
    await super.put(key, value);
    if (key == 'appearance') {
      unreadable = true;
      throw StateError('write failed');
    }
  }
}

class _CommitThenFailBox extends _MemoryBox {
  @override
  Future<void> put(dynamic key, String value) async {
    await super.put(key, value);
    if (key == 'appearance') throw StateError('compaction failure');
  }
}

class _DelayedStore extends LocalMacroStore {
  _DelayedStore(super.box);
  final gate = Completer<void>();
  @override
  Future<void> saveForestDusk(bool enabled) => gate.future;
}

class _SlowGateway extends _Gateway {
  final result = Completer<UpdateCandidate?>();
  @override
  Future<UpdateCandidate?> check() => result.future;
}

class _VersionGateway extends _Gateway {
  _VersionGateway(this.version);
  final int version;
  @override
  Future<UpdateCandidate?> check() async => UpdateCandidate(
    versionCode: version,
    url: 'https://example.com/a',
    sha256: 'x',
    sizeBytes: 1,
  );
}

class _Gateway implements UpdateGateway {
  int checks = 0;
  @override
  Future<UpdateCandidate?> check() async {
    checks++;
    return const UpdateCandidate(
      versionCode: 99,
      url: 'https://example.com/test.apk',
      sha256: 'x',
      sizeBytes: 1,
    );
  }

  @override
  Future<UpdateInstallResult> install(UpdateCandidate candidate) async =>
      UpdateInstallResult.installerStarted;
  @override
  Future<void> openInstallPermissionSettings() async {}
}
