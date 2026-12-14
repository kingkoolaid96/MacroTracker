import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/app.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/home/presentation/home_screen.dart';
import 'package:macro_tracker/features/weight/data/weight_entry_store.dart';

class _Box implements Box<String> {
  final data = <dynamic, String>{};
  bool delay = false;
  final gate = Completer<void>();
  @override
  String? get(dynamic key, {String? defaultValue}) => data[key] ?? defaultValue;
  @override
  Future<void> put(dynamic key, String value) async {
    final before = data[key];
    data[key] = value; // Model Hive's optimistic in-memory update.
    if (delay && key == 'foodEntries') {
      try {
        await gate.future;
      } catch (_) {
        if (before == null) {
          data.remove(key);
        } else {
          data[key] = before;
        }
        rethrow;
      }
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final date in [
    DateTime(2100, 1, 2),
    DateTime(2200),
    DateTime(2200, 1, 2),
    DateTime(2201),
    DateTime(1899, 12, 31),
  ]) {
    testWidgets('Home date picker accepts selected $date without changing it', (
      tester,
    ) async {
      final store = LocalMacroStore(_Box());
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'day',
          date: date,
          name: 'Selected meal',
          nutrition: const NutritionValues(calories: 123),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(store: store, initialDate: date),
        ),
      );
      expect(find.text('123 kcal'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.calendar_today_outlined));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final picker = tester.widget<CalendarDatePicker>(
        find.byType(CalendarDatePicker),
      );
      expect(picker.initialDate, date);
      expect(picker.firstDate.isAfter(date), isFalse);
      expect(picker.lastDate.isBefore(date), isFalse);
      expect(picker.lastDate.isBefore(DateTime(2200)), isFalse);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('123 kcal'), findsOneWidget);
      expect(store.listFoodEntries().single.date, date);
    });
  }

  for (final boundary in [
    DateTime(2100),
    DateTime(2200, 12, 31),
    DateTime(1900),
  ]) {
    testWidgets(
      'Home navigation beyond picker boundary from $boundary remains usable',
      (tester) async {
        final before = boundary.year == 1900;
        final target = DateTime(
          boundary.year,
          boundary.month,
          boundary.day + (before ? -1 : 1),
        );
        final store = LocalMacroStore(_Box());
        await store.addFoodEntry(
          FoodLogEntry(
            id: 'target',
            date: target,
            name: 'Target',
            nutrition: const NutritionValues(calories: 145),
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: HomeScreen(store: store, initialDate: boundary),
          ),
        );
        await tester.tap(find.byTooltip(before ? 'Previous day' : 'Next day'));
        await tester.pumpAndSettle();
        expect(find.text('145 kcal'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.calendar_today_outlined));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester
              .widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
              .initialDate,
          target,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('145 kcal'), findsOneWidget);
        expect(store.listFoodEntries().single.date, target);
      },
    );
  }

  for (final year in [2100, 2200]) {
    testWidgets('actual app route selects year $year in the Home date picker', (
      tester,
    ) async {
      final store = LocalMacroStore(_Box());
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'future',
          date: DateTime(year),
          name: 'Future meal',
          nutrition: const NutritionValues(calories: 222),
        ),
      );
      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: store,
          weightStore: WeightEntryStore(_Box()),
          searchSources: const [],
        ),
      );
      await tester.tap(find.byIcon(Icons.calendar_today_outlined));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(DatePickerDialog),
          matching: find.byIcon(Icons.edit_outlined),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '01/01/$year');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('222 kcal'), findsOneWidget);
      await tester.tap(find.byTooltip('Next day'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.calendar_today_outlined));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
            .initialDate,
        DateTime(year, 1, 2),
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      expect(find.text('222 kcal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final deleteFails in [false, true]) {
    testWidgets(
      'add waits for pending ${deleteFails ? 'failed' : 'successful'} delete without losing foods',
      (tester) async {
        final box = _Box();
        final store = LocalMacroStore(box);
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        await store.addFoodEntry(
          FoodLogEntry(
            id: 'original',
            date: today,
            name: 'Original',
            nutrition: const NutritionValues(calories: 100),
          ),
        );
        await tester.pumpWidget(
          MacroTrackerApp(
            macroStore: store,
            weightStore: WeightEntryStore(_Box()),
            searchSources: const [],
          ),
        );
        await tester.ensureVisible(find.byTooltip('Delete Original'));
        await tester.tap(find.byTooltip('Delete Original'));
        await tester.pumpAndSettle();
        box.delay = true;
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
        await tester.tap(find.byKey(const Key('home-food-log-add')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Manual entry'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('food-name-field')),
          'New meal',
        );
        await tester.enterText(find.byKey(const Key('calories-field')), '75');
        await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
        await tester.pump();
        expect(find.text('Log food'), findsOneWidget);
        expect(
          store.listFoodEntries().any((e) => e.name == 'New meal'),
          isFalse,
        );
        box.delay = false;
        if (deleteFails) {
          box.gate.completeError(StateError('rollback'));
        } else {
          box.gate.complete();
        }
        await tester.pumpAndSettle();
        expect(find.text('Home'), findsOneWidget);
        expect(find.text(deleteFails ? '175 kcal' : '75 kcal'), findsOneWidget);
        expect(
          store.listFoodEntries().any((e) => e.id == 'original'),
          deleteFails,
        );
        expect(
          store.listFoodEntries().singleWhere((e) => e.name == 'New meal').date,
          today,
        );
        if (deleteFails) {
          expect(
            find.text('Could not delete food. Please try again.'),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final fail in [false, true]) {
    for (final cover in [false, true]) {
      testWidgets(
        'Home pending delete ${fail ? 'rollback' : 'success'} while ${cover ? 'covered' : 'date changes'}',
        (tester) async {
          if (fail && cover) {
            tester.view.physicalSize = const Size(320, 640);
            tester.view.devicePixelRatio = 1;
            tester.platformDispatcher.textScaleFactorTestValue = 1.3;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
          }
          final box = _Box();
          final store = LocalMacroStore(box);
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          final yesterday = DateTime(now.year, now.month, now.day - 1);
          await store.addFoodEntry(
            FoodLogEntry(
              id: 'today',
              date: today,
              name: 'Today meal',
              nutrition: const NutritionValues(calories: 100),
            ),
          );
          await store.addFoodEntry(
            FoodLogEntry(
              id: 'yesterday',
              date: yesterday,
              name: 'Yesterday meal',
              nutrition: const NutritionValues(calories: 200),
            ),
          );
          await tester.pumpWidget(
            MacroTrackerApp(
              macroStore: store,
              weightStore: WeightEntryStore(_Box()),
              searchSources: const [],
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('100 kcal'), findsOneWidget);
          await tester.ensureVisible(find.byTooltip('Delete Today meal'));
          await tester.tap(find.byTooltip('Delete Today meal'));
          await tester.pumpAndSettle();
          box.delay = true;
          await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
          await tester.pumpAndSettle();
          expect(box.gate.isCompleted, isFalse);
          if (cover && fail) {
            ScaffoldMessenger.of(
              tester.element(find.text('Home')),
            ).showSnackBar(
              const SnackBar(
                content: Text('Important message'),
                duration: Duration(seconds: 30),
              ),
            );
            await tester.pump();
          }
          if (cover) {
            await tester.tap(find.byTooltip('Settings'));
            await tester.pumpAndSettle();
            expect(find.text('Nighttime Solarpunk'), findsOneWidget);
          } else {
            await tester.tap(find.byTooltip('Previous day'));
            await tester.pumpAndSettle();
            expect(find.text('200 kcal'), findsOneWidget);
            expect(find.text('Yesterday meal'), findsOneWidget);
            await tester.tap(find.byTooltip('Next day'));
            await tester.pumpAndSettle();
            expect(find.text('100 kcal'), findsOneWidget);
            expect(find.text('Today meal'), findsOneWidget);
            await tester.ensureVisible(
              find.byKey(const Key('home-food-log-add')),
            );
            await tester.tap(find.byKey(const Key('home-food-log-add')));
            await tester.pumpAndSettle();
            expect(find.text('Log food'), findsOneWidget);
            await tester.pageBack();
            await tester.pumpAndSettle();
            expect(find.text('100 kcal'), findsOneWidget);
            expect(find.text('Today meal'), findsOneWidget);
            await tester.tap(find.byTooltip('Previous day'));
            await tester.pumpAndSettle();
          }
          if (fail) {
            box.gate.completeError(StateError('rollback'));
          } else {
            box.gate.complete();
          }
          await tester.pumpAndSettle();
          if (cover) {
            await tester.pump(const Duration(seconds: 10));
            expect(find.text('Nighttime Solarpunk'), findsOneWidget);
            expect(
              find.text('Could not delete food. Please try again.'),
              findsNothing,
            );
            await tester.pageBack();
            await tester.pump(const Duration(milliseconds: 50));
            expect(
              find.text('Could not delete food. Please try again.'),
              findsNothing,
            );
            await tester.pumpAndSettle();
          } else {
            expect(find.text('200 kcal'), findsOneWidget);
            expect(find.text('Yesterday meal'), findsOneWidget);
            await tester.tap(find.byTooltip('Next day'));
            await tester.pumpAndSettle();
          }
          expect(find.text(fail ? '100 kcal' : '0 kcal'), findsOneWidget);
          expect(find.text('Today meal'), fail ? findsOneWidget : findsNothing);
          expect(store.listFoodEntries().any((e) => e.id == 'today'), fail);
          expect(
            store
                .listFoodEntries()
                .singleWhere((e) => e.id == 'yesterday')
                .nutrition
                .calories,
            200,
          );
          if (fail) {
            expect(
              find.text('Could not delete food. Please try again.'),
              findsOneWidget,
            );
            if (cover) expect(find.text('Important message'), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
