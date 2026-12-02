/// Editable values inferred from already-recognized nutrition-label text.
class NutritionLabelDraft {
  const NutritionLabelDraft({
    this.servingDescription,
    this.servingGrams,
    this.calories,
    this.totalFatGrams,
    this.totalCarbohydrateGrams,
    this.proteinGrams,
    this.dietaryFiberGrams,
  });

  final String? servingDescription;
  final double? servingGrams;
  final double? calories;
  final double? totalFatGrams;
  final double? totalCarbohydrateGrams;
  final double? proteinGrams;
  final double? dietaryFiberGrams;
}

/// Best-effort parser for plain text already obtained from a product label.
class NutritionLabelParser {
  NutritionLabelParser._();

  static NutritionLabelDraft parse(String text) {
    final lines = text.split(RegExp(r'\r?\n'));
    String? servingDescription;
    double? servingGrams;

    for (final line in lines) {
      final serving = RegExp(
        r'^\s*serving\s+size\s*:?\s*(.*?)\s*$',
        caseSensitive: false,
      ).firstMatch(line);
      if (serving != null && serving.group(1)!.isNotEmpty) {
        servingDescription = serving.group(1);
        final grams = RegExp(
          r'(\d+(?:\.\d+)?)\s*(?:g|grams?)\b',
          caseSensitive: false,
        ).firstMatch(servingDescription!);
        servingGrams = double.tryParse(grams?.group(1) ?? '');
        break;
      }
    }

    return NutritionLabelDraft(
      servingDescription: servingDescription,
      servingGrams: servingGrams,
      calories: _value(lines, r'calories'),
      totalFatGrams: _value(lines, r'total\s+fat'),
      totalCarbohydrateGrams: _value(lines, r'total\s+carbohydrate'),
      proteinGrams: _value(lines, r'protein'),
      dietaryFiberGrams: _value(lines, r'dietary\s+fiber'),
    );
  }

  static double? _value(Iterable<String> lines, String label) {
    final pattern = RegExp(
      '^\\s*$label\\s*:?\\s*(\\d+(?:\\.\\d+)?)\\s*(?:g|grams?)?\\s*\$',
      caseSensitive: false,
    );
    for (final line in lines) {
      final match = pattern.firstMatch(line);
      if (match != null) return double.tryParse(match.group(1)!);
    }
    return null;
  }
}
