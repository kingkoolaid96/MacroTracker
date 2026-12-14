import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/core/theme/app_theme.dart' hide SolarColors;
import 'package:macro_tracker/core/theme/solar_tokens.dart';

void main() {
  testWidgets('selected palette is available through the theme', (
    tester,
  ) async {
    SolarPalette? selected;
    await tester.pumpWidget(
      MaterialApp(
        theme: SolarTheme.build(forestDusk: true),
        home: Builder(
          builder: (context) {
            selected = SolarPalette.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(selected!.sky, const Color(0xFF181B17));
    expect(selected!.sky, isNot(SolarColors.sky));
  });
  test(
    'both runtime palettes retain semantic colors and accessible surfaces',
    () {
      for (final forest in [false, true]) {
        final theme = SolarTheme.build(forestDusk: forest);
        final p = theme.extension<SolarPalette>()!;
        expect(p.calories, p.cyan);
        expect(p.protein, p.green);
        expect(p.carbs, p.gold);
        expect(p.fiber, p.lime);
        expect(p.fat, forest ? const Color(0xFF85DFD3) : SolarColors.fat);
        expect({p.calories, p.protein, p.carbs, p.fat, p.fiber}, hasLength(5));
        for (final surface in [p.sky, p.twilight, p.card]) {
          for (final ink in [
            p.text,
            p.secondaryText,
            p.mutedText,
            p.calories,
            p.protein,
            p.carbs,
            p.fat,
            p.fiber,
            p.error,
          ]) {
            expect(
              contrast(ink, surface),
              greaterThanOrEqualTo(4.5),
              reason: '$forest $ink on $surface',
            );
          }
        }
        for (final border in [
          theme.inputDecorationTheme.enabledBorder!,
          theme.inputDecorationTheme.focusedBorder!,
          theme.inputDecorationTheme.errorBorder!,
          theme.inputDecorationTheme.focusedErrorBorder!,
        ]) {
          for (final surface in [p.sky, p.twilight, p.card]) {
            expect(
              contrast(border.borderSide.color, surface),
              greaterThanOrEqualTo(3),
              reason: '$forest $border on $surface',
            );
          }
        }
        expect(theme.scaffoldBackgroundColor, p.sky);
        expect(theme.cardTheme.color, p.card);
        expect(theme.dialogTheme.backgroundColor, p.card);
        expect(theme.appBarTheme.backgroundColor, p.twilight);
        expect(theme.inputDecorationTheme.fillColor, p.twilight);
        expect(theme.colorScheme.primary, p.cyan);
        expect(
          theme.filledButtonTheme.style!.backgroundColor!.resolve({}),
          p.cyan,
        );
        expect(
          contrast(theme.colorScheme.onPrimary, p.cyan),
          greaterThanOrEqualTo(4.5),
        );
      }
      expect(
        SolarTheme.build().extension<SolarPalette>(),
        SolarPalette.nighttime,
      );
      expect(
        SolarPalette.nighttime.lerp(SolarPalette.forestDusk, 1).sky,
        SolarPalette.forestDusk.sky,
      );
      expect(
        SolarPalette.nighttime.copyWith(sky: Colors.black).sky,
        Colors.black,
      );
    },
  );

  test('nutrient roles use their specified colors', () {
    expect(SolarColors.calories, SolarColors.skyGlow);
    expect(SolarColors.protein, SolarColors.leafGreen);
    expect(SolarColors.carbs, SolarColors.solarGold);
    expect(SolarColors.fat, const Color(0xFF74E0D5));
    expect(SolarColors.fiber, SolarColors.orbitLime);
  });

  test('palette and nutrient identities are stable', () {
    expect(
      [
        SolarColors.sky,
        SolarColors.twilight,
        SolarColors.card,
        SolarColors.border,
        SolarColors.cyan,
        SolarColors.green,
        SolarColors.lime,
        SolarColors.gold,
        SolarColors.text,
        SolarColors.secondaryText,
        SolarColors.mutedText,
        SolarColors.error,
      ],
      [
        const Color(0xFF0F1C2E),
        const Color(0xFF13263A),
        const Color(0xFF193247),
        const Color(0xFF24465C),
        const Color(0xFF45C6F5),
        const Color(0xFF7ED957),
        const Color(0xFFB7F34A),
        const Color(0xFFFFC93D),
        const Color(0xFFF6F1E7),
        const Color(0xFFD9E7EF),
        const Color(0xFF9BB6C5),
        const Color(0xFFFF7B7B),
      ],
    );
    expect(
      [
        SolarColors.nightSky,
        SolarColors.deepTwilight,
        SolarColors.glassCanopy,
        SolarColors.softHorizon,
        SolarColors.skyGlow,
        SolarColors.leafGreen,
        SolarColors.orbitLime,
        SolarColors.solarGold,
        SolarColors.moonCream,
        SolarColors.softCloud,
        SolarColors.mistBlue,
        SolarColors.softCoral,
      ],
      [
        SolarColors.sky,
        SolarColors.twilight,
        SolarColors.card,
        SolarColors.border,
        SolarColors.cyan,
        SolarColors.green,
        SolarColors.lime,
        SolarColors.gold,
        SolarColors.text,
        SolarColors.secondaryText,
        SolarColors.mutedText,
        SolarColors.error,
      ],
    );
    expect(SolarColors.fat, const Color(0xFF74E0D5));
    expect(SolarColors.fat, isNot(SolarColors.lime));
    final nutrients = [
      SolarColors.calories,
      SolarColors.protein,
      SolarColors.carbs,
      SolarColors.fat,
      SolarColors.fiber,
    ];
    expect(nutrients.toSet(), hasLength(5));
    for (final color in nutrients) {
      expect(contrast(color, SolarColors.card), greaterThanOrEqualTo(4.5));
    }
  });

  test('text and actions have accessible contrast on their surfaces', () {
    for (final surface in [
      SolarColors.sky,
      SolarColors.twilight,
      SolarColors.card,
    ]) {
      for (final ink in [
        SolarColors.text,
        SolarColors.secondaryText,
        SolarColors.mutedText,
        SolarColors.cyan,
        SolarColors.error,
      ]) {
        expect(
          contrast(ink, surface),
          greaterThanOrEqualTo(4.5),
          reason: '$ink on $surface',
        );
      }
    }
    expect(
      contrast(SolarColors.sky, SolarColors.cyan),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets(
    'applied input borders contrast with fill and adjacent surfaces',
    (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      final theme = SolarTheme.build();

      for (final state in ['enabled', 'focused', 'error', 'focused error']) {
        final focused = state.contains('focused');
        final error = state.contains('error');
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: TextField(
                focusNode: focus,
                decoration: InputDecoration(errorText: error ? 'Error' : null),
              ),
            ),
          ),
        );
        if (focused) {
          focus.requestFocus();
        } else {
          focus.unfocus();
        }
        await tester.pumpAndSettle();
        final decoration = tester
            .widget<InputDecorator>(find.byType(InputDecorator))
            .decoration;
        expect(focus.hasFocus, focused, reason: state);
        expect(decoration.errorText != null, error, reason: state);
        final border = error
            ? (focused ? decoration.focusedErrorBorder : decoration.errorBorder)
            : (focused ? decoration.focusedBorder : decoration.enabledBorder);
        expect(border, isA<OutlineInputBorder>(), reason: state);
        expect(border!.borderSide.width, focused ? 2 : 1, reason: state);
        final color = border.borderSide.color;
        for (final adjacent in [
          decoration.fillColor!,
          theme.scaffoldBackgroundColor,
          theme.cardTheme.color!,
        ]) {
          expect(
            contrast(color, adjacent),
            greaterThanOrEqualTo(3),
            reason: '$state border $color on $adjacent',
          );
        }
      }
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(body: TextField(enabled: false)),
        ),
      );
      final disabled = tester.widget<InputDecorator>(
        find.byType(InputDecorator),
      );
      expect(disabled.decoration.enabled, isFalse);
      // Disabled controls keep Material's subdued default; inactive components
      // are exempt from the active controls' non-text contrast requirement.
      expect(disabled.decoration.disabledBorder, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test('shared decoration and component tokens are configured', () {
    final theme = SolarTheme.build();
    expect(SolarDecorations.skyGradient.colors, [
      SolarColors.twilight,
      SolarColors.sky,
    ]);
    expect(SolarDecorations.cardGradient.colors, [
      SolarColors.card,
      SolarColors.twilight,
    ]);
    expect(SolarDecorations.accentGradient.colors, [
      SolarColors.cyan,
      SolarColors.green,
    ]);
    expect(
      SolarDecorations.radiusSmall,
      lessThan(SolarDecorations.radiusMedium),
    );
    expect(
      SolarDecorations.radiusMedium,
      lessThan(SolarDecorations.radiusLarge),
    );
    expect(SolarDecorations.border.color, SolarColors.border);
    expect(SolarDecorations.cardShadow, isNotEmpty);
    expect(theme.navigationBarTheme.backgroundColor, SolarColors.twilight);
    expect(theme.inputDecorationTheme.fillColor, SolarColors.twilight);
    expect(
      theme.inputDecorationTheme.focusedErrorBorder,
      isA<OutlineInputBorder>(),
    );
    expect(
      theme.inputDecorationTheme.focusedErrorBorder!.borderSide.color,
      SolarColors.error,
    );
    expect(
      theme.filledButtonTheme.style!.backgroundColor!.resolve({}),
      SolarColors.cyan,
    );
    expect(
      theme.filledButtonTheme.style!.foregroundColor!.resolve({}),
      SolarColors.sky,
    );
  });
}

double contrast(Color a, Color b) {
  final values = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (values.last + .05) / (values.first + .05);
}
