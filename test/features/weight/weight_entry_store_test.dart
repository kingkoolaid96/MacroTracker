import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/features/weight/data/weight_entry_store.dart';
import 'package:macro_tracker/features/weight/domain/weight_entry.dart';

void main() {
  late Directory directory;
  late Box<String> box;
  late WeightEntryStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('weight-store-test-');
    Hive.init(directory.path);
    box = await Hive.openBox<String>('weight-store-test');
    store = WeightEntryStore(box);
  });

  tearDown(() async {
    await box.close();
    await Hive.deleteBoxFromDisk('weight-store-test');
    await directory.delete(recursive: true);
  });

  test('round-trips entered value, unit, and local calendar date', () async {
    final entry = WeightEntry(
      date: DateTime(2026, 8, 9, 23, 47),
      value: 154.25,
      unit: WeightUnit.lb,
    );
    await store.saveEntry(entry);

    await box.close();
    box = await Hive.openBox<String>('weight-store-test');
    store = WeightEntryStore(box);
    final restored = store.listEntries().single;

    expect(restored.date, DateTime(2026, 8, 9));
    expect(restored.date.isUtc, isFalse);
    expect(restored.value, 154.25);
    expect(restored.unit, WeightUnit.lb);
  });

  test('replaces an existing entry for the same local calendar day', () async {
    await store.saveEntry(
      WeightEntry(date: DateTime(2026, 8, 9), value: 70, unit: WeightUnit.kg),
    );
    await store.saveEntry(
      WeightEntry(
        date: DateTime(2026, 8, 9, 18),
        value: 153,
        unit: WeightUnit.lb,
      ),
    );

    final entries = store.listEntries();
    expect(entries, hasLength(1));
    expect(entries.single.value, 153);
    expect(entries.single.unit, WeightUnit.lb);
    expect(await store.deleteEntry(DateTime(2026, 8, 9)), isTrue);
    expect(await store.deleteEntry(DateTime(2026, 8, 9)), isFalse);
    expect(store.listEntries(), isEmpty);
  });
}
