import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/features/label_scan/nutrition_label_parser.dart';

void main() {
  group('NutritionLabelParser', () {
    test('parses common nutrition facts and serving information', () {
      final draft = NutritionLabelParser.parse('''
Serving size 30 g (about 1 cup)
Calories 160
Total Fat 8 g
Total Carbohydrate 20g
Protein 5 g
Dietary Fiber 3 g
''');

      expect(draft.servingDescription, '30 g (about 1 cup)');
      expect(draft.servingGrams, 30);
      expect(draft.calories, 160);
      expect(draft.totalFatGrams, 8);
      expect(draft.totalCarbohydrateGrams, 20);
      expect(draft.proteinGrams, 5);
      expect(draft.dietaryFiberGrams, 3);
    });

    test('parses realistic OCR labels with daily values and split amounts', () {
      final draft = NutritionLabelParser.parse('''
Nutrition Facts
Serving Size: 2/3 cup (55 g)
Amount Per Serving
Calories
230
% Daily Value*
Total Fat 8g 10% DV
Saturated Fat
1 g 5% Daily Value
Trans Fat 0 g
Total Carbohydrate: 37 g (%DV 13%)
Dietary Fiber
4g 14 %DV
Total Sugars 12 g
Protein 3g
Sodium 160mg 7% DV
''');

      expect(draft.calories, 230);
      expect(draft.totalFatGrams, 8);
      expect(draft.totalCarbohydrateGrams, 37);
      expect(draft.dietaryFiberGrams, 4);
      expect(draft.proteinGrams, 3);
    });

    test('does not read a daily-value percentage as a nutrient amount', () {
      final draft = NutritionLabelParser.parse('''
Calories
10% DV
Total Fat
5% Daily Value
''');

      expect(draft.calories, isNull);
      expect(draft.totalFatGrams, isNull);
    });

    test('leaves absent nutrition values unset', () {
      final draft = NutritionLabelParser.parse('Calories 90\nProtein 4 g');

      expect(draft.calories, 90);
      expect(draft.proteinGrams, 4);
      expect(draft.totalFatGrams, isNull);
      expect(draft.totalCarbohydrateGrams, isNull);
      expect(draft.dietaryFiberGrams, isNull);
      expect(draft.servingDescription, isNull);
      expect(draft.servingGrams, isNull);
    });

    test('does not parse malformed numeric values', () {
      final draft = NutritionLabelParser.parse('''
Calories: --
Total Fat: 8..2 g
Total Carbohydrate: 20g+
Protein: 5 g
''');

      expect(draft.calories, isNull);
      expect(draft.totalFatGrams, isNull);
      expect(draft.totalCarbohydrateGrams, isNull);
      expect(draft.proteinGrams, 5);
    });

    test('does not treat saturated fat or sugars as total nutrients', () {
      final draft = NutritionLabelParser.parse('''
Saturated Fat 6 g
Total Sugars 12 g
Includes 10 g Added Sugars
''');

      expect(draft.totalFatGrams, isNull);
      expect(draft.totalCarbohydrateGrams, isNull);
    });
  });
}
