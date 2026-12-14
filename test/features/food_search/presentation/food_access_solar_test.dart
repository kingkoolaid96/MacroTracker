import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/features/food_search/presentation/food_source_access_panel.dart';
import 'package:macro_tracker/core/theme/app_theme.dart';

void main() {
  testWidgets(
    'food source sections have rounded surfaces at narrow large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: SolarTheme.build(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 700),
              textScaler: TextScaler.linear(1.3),
            ),
            child: Scaffold(
              body: ListView(
                children: [
                  FoodSourceAccessPanel(
                    offUsername: null,
                    usdaKeySet: false,
                    onSignIn: (_, _) async {},
                    onSignOut: () async {},
                    onSaveUsdaKey: (_) async {},
                    onClearUsdaKey: () async {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      for (final heading in ['Open Food Facts', 'USDA FoodData Central']) {
        final cards = find.ancestor(
          of: find.text(heading),
          matching: find.byType(Card),
        );
        expect(cards, findsOneWidget);
        expect(tester.widget<Card>(cards).shape, isA<RoundedRectangleBorder>());
      }
      expect(
        find.text('Manual entries do not need an account or API key.'),
        findsOneWidget,
      );
    },
  );
}
