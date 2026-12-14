import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';

void main() {
  for (final authoritative in [false, true]) {
    for (final sameDay in [false, true]) {
      test(
        'duplicate global IDs fail closed in ${authoritative ? 'state' : 'legacy'} on ${sameDay ? 'same day' : 'different days'}',
        () async {
          final dir = await Directory.systemTemp.createTemp(
            'category-duplicates-',
          );
          Hive.init(dir.path);
          var box = await Hive.openBox<String>('duplicates');
          final records = [
            {
              'id': 'reused',
              'name': 'First',
              'date': '2026-04-05',
              'unknown': {'x': 1},
            },
            {
              'id': 'reused',
              'name': 'Second',
              'date': sameDay ? '2026-04-05' : '2026-04-06',
              'unknown': [2],
            },
          ];
          final legacy = jsonEncode(records);
          final state = jsonEncode({
            'version': 1,
            'records': records,
            'days': <String>[],
            'unknown': 42,
          });
          try {
            await box.put('foodCategories', legacy);
            if (authoritative) await box.put('foodCategoriesState', state);
            final store = LocalMacroStore(box);
            final day = DateTime(2026, 4, 5);
            expect(() => store.listFoodCategories(day), throwsFormatException);
            expect(
              () => store.ensureFoodCategoriesForDay(day),
              throwsFormatException,
            );
            expect(
              () => store.addFoodCategory(
                FoodCategory(id: 'new', name: 'Snack', date: day),
              ),
              throwsFormatException,
            );
            expect(box.get('foodCategories'), legacy);
            expect(
              box.get('foodCategoriesState'),
              authoritative ? state : isNull,
            );
            await box.close();
            box = await Hive.openBox<String>('duplicates');
            expect(box.get('foodCategories'), legacy);
            expect(
              box.get('foodCategoriesState'),
              authoritative ? state : isNull,
            );
            expect(
              () => LocalMacroStore(box).listFoodCategories(day),
              throwsFormatException,
            );
          } finally {
            await box.close();
            await Hive.deleteBoxFromDisk('duplicates');
            await dir.delete(recursive: true);
          }
        },
      );
    }
  }

  test(
    'category add may commit then throw; readback and reopen reveal actual result',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'category-add-compact-',
      );
      Hive.init(dir.path);
      var box = await Hive.openBox<String>(
        'add-compact',
        compactionStrategy: (_, _) => throw StateError('compaction failed'),
      );
      final day = DateTime(2026, 4, 5);
      try {
        final store = LocalMacroStore(box);
        await expectLater(
          store.addFoodCategory(
            FoodCategory(id: 'custom', name: ' Snack ', date: day),
          ),
          throwsStateError,
        );
        final visible = store.listFoodCategories(day);
        expect(visible.map((c) => c.id), ['custom']);
        expect(visible.single.name, 'Snack');
        await box.close();
        box = await Hive.openBox<String>('add-compact');
        final reopened = LocalMacroStore(box);
        expect(reopened.listFoodCategories(day).single.id, 'custom');
        expect(
          () => reopened.addFoodCategory(
            FoodCategory(id: 'custom', name: 'Snack', date: day),
          ),
          throwsStateError,
        );
      } finally {
        await box.close();
        await Hive.deleteBoxFromDisk('add-compact');
        await dir.delete(recursive: true);
      }
    },
  );
}
