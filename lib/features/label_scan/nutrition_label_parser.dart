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

  static double? _value(List<String> lines, String label) {
    final escaped = label
        .replaceAll(r'\s+', ' ')
        .split(' ')
        .map(RegExp.escape)
        .join(r'[\s\-.,]*');
    final labelOnly = RegExp(
      r'^\s*' + escaped + r'\s*[:\-.,]?\s*$',
      caseSensitive: false,
    );
    final full = RegExp(
      r'^\s*' + escaped + r'\s*[:\-.,]?\s*(.*?)\s*$',
      caseSensitive: false,
    );
    final amount = RegExp(
      r'^(\d+(?:\.\d+)?)\s*(?:g|grams?)?\s*(?:(?:\(?\s*)?(?:\d+(?:\.\d+)?\s*%\s*(?:D\s*V|Daily\s+Value)?|%\s*D\s*V(?:\s*\d+(?:\.\d+)?\s*%?)?)(?:\s*\))?)?\s*$',
      caseSensitive: false,
    );
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (labelOnly.hasMatch(line)) {
        if (i + 1 < lines.length) {
          final nextLine = lines[i + 1].trim();
          return _parse(amount.firstMatch(nextLine), nextLine);
        }
        return null;
      }
      final match = full.firstMatch(line);
      if (match == null) continue;
      final amountText = match.group(1)!;
      return _parse(amount.firstMatch(amountText), amountText);
    }
    return null;
  }

  static double? _parse(RegExpMatch? match, String amountText) {
    if (RegExp(r'^\d+(?:\.\d+)?\s*%').hasMatch(amountText)) return null;
    return match == null ? null : double.tryParse(match.group(1)!);
  }
}
