import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/features/food_search/presentation/food_source_access_panel.dart';

void main() {
  testWidgets(
    'secret fields disable keyboard suggestions and personalization',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FoodSourceAccessPanel(
                offUsername: null,
                usdaKeySet: false,
                onSignIn: (_, _) async {},
                onSignOut: () async {},
                onSaveUsdaKey: (_) async {},
                onClearUsdaKey: () async {},
              ),
            ),
          ),
        ),
      );
      for (final label in ['Password', 'USDA API key']) {
        final field = tester.widget<TextField>(
          find.widgetWithText(TextField, label),
        );
        expect(field.obscureText, isTrue);
        expect(field.autocorrect, isFalse);
        expect(field.enableSuggestions, isFalse);
        expect(field.enableIMEPersonalizedLearning, isFalse);
      }
    },
  );

  testWidgets('empty credentials cannot trigger a sign in', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FoodSourceAccessPanel(
              offUsername: null,
              usdaKeySet: false,
              onSignIn: (_, _) async {
                calls++;
              },
              onSignOut: () async {},
              onSaveUsdaKey: (_) async {},
              onClearUsdaKey: () async {},
            ),
          ),
        ),
      ),
    );
    final button = find.widgetWithText(TextButton, 'Sign in');
    expect(tester.widget<TextButton>(button).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Username'), 'alice');
    await tester.pump();
    expect(tester.widget<TextButton>(button).onPressed, isNull);
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'secret',
    );
    await tester.pump();
    expect(tester.widget<TextButton>(button).onPressed, isNotNull);
    expect(calls, 0);
  });

  testWidgets('an external login transition clears the hidden password', (
    tester,
  ) async {
    String? signedIn;
    late StateSetter rebuild;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return SingleChildScrollView(
                child: FoodSourceAccessPanel(
                  offUsername: signedIn,
                  usdaKeySet: false,
                  onSignIn: (_, _) async {},
                  onSignOut: () async {},
                  onSaveUsdaKey: (_) async {},
                  onClearUsdaKey: () async {},
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'old-secret',
    );
    rebuild(() => signedIn = 'alice');
    await tester.pump();
    rebuild(() => signedIn = null);
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'Password'))
          .controller!
          .text,
      isEmpty,
    );
  });

  testWidgets(
    'panel fits a narrow phone and explains manual entry is optional',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const Text('Other content'),
                  FoodSourceAccessPanel(
                    offUsername: null,
                    usdaKeySet: false,
                    onSignIn: (_, _) async {},
                    onSignOut: () async {},
                    onSaveUsdaKey: (_) async {},
                    onClearUsdaKey: () async {},
                  ),
                  const Text('Manual food entry'),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.textContaining('Manual entries'), findsOneWidget);
      expect(find.text('Other content'), findsOneWidget);
      await tester.ensureVisible(find.text('Manual food entry'));
      expect(find.text('Manual food entry'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('key removal is single-flight and hides callback errors', (
    tester,
  ) async {
    final pending = Completer<void>();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FoodSourceAccessPanel(
              offUsername: null,
              usdaKeySet: true,
              onSignIn: (_, _) async {},
              onSignOut: () async {},
              onSaveUsdaKey: (_) async {},
              onClearUsdaKey: () {
                calls++;
                return pending.future;
              },
            ),
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.text('Remove key'));
    await tester.tap(find.text('Remove key'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Remove key'))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'USDA API key'))
          .enabled,
      isFalse,
    );
    expect(calls, 1);
    pending.completeError(Exception('sensitive removal detail'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not remove the key. Please try again.'),
      findsOneWidget,
    );
    expect(find.textContaining('sensitive removal detail'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sign out is single-flight and hides callback errors', (
    tester,
  ) async {
    final pending = Completer<void>();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FoodSourceAccessPanel(
              offUsername: 'alice',
              usdaKeySet: false,
              onSignIn: (_, _) async {},
              onSignOut: () {
                calls++;
                return pending.future;
              },
              onSaveUsdaKey: (_) async {},
              onClearUsdaKey: () async {},
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Sign out'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Sign out'))
          .onPressed,
      isNull,
    );
    expect(calls, 1);
    pending.completeError(Exception('sensitive signout detail'));
    await tester.pumpAndSettle();
    expect(
      find.text('Signed out locally; the server session could not be revoked.'),
      findsOneWidget,
    );
    expect(find.textContaining('sensitive signout detail'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('USDA save is single-flight and failures are safe', (
    tester,
  ) async {
    final pending = Completer<void>();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FoodSourceAccessPanel(
              offUsername: null,
              usdaKeySet: true,
              onSignIn: (_, _) async {},
              onSignOut: () async {},
              onSaveUsdaKey: (_) {
                calls++;
                return pending.future;
              },
              onClearUsdaKey: () async {},
            ),
          ),
        ),
      ),
    );
    final keyField = find.widgetWithText(TextField, 'USDA API key');
    await tester.enterText(keyField, 'private-key');
    await tester.pump();
    await tester.ensureVisible(find.text('Save key'));
    await tester.tap(find.text('Save key'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.widget<TextField>(keyField).enabled, isFalse);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Save key'))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Remove key'))
          .onPressed,
      isNull,
    );
    expect(calls, 1);
    pending.completeError(Exception('key leaked private-key'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not save the key. Please try again.'),
      findsOneWidget,
    );
    expect(find.textContaining('key leaked'), findsNothing);
    expect(find.textContaining('private-key'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('login disables controls and shows progress until completion', (
    tester,
  ) async {
    final pending = Completer<void>();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FoodSourceAccessPanel(
              offUsername: null,
              usdaKeySet: false,
              onSignIn: (_, _) {
                calls++;
                return pending.future;
              },
              onSignOut: () async {},
              onSaveUsdaKey: (_) async {},
              onClearUsdaKey: () async {},
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, 'Username'), 'alice');
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'secret',
    );
    await tester.pump();
    await tester.tap(find.text('Sign in'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Sign in'))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'Password'))
          .enabled,
      isFalse,
    );
    expect(calls, 1);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets(
    'login failures show a safe message without disclosing the password',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FoodSourceAccessPanel(
                offUsername: null,
                usdaKeySet: false,
                onSignIn: (_, password) async =>
                    throw Exception('server leaked $password'),
                onSignOut: () async {},
                onSaveUsdaKey: (_) async {},
                onClearUsdaKey: () async {},
              ),
            ),
          ),
        ),
      );
      final passwordField = find.widgetWithText(TextField, 'Password');
      expect(tester.widget<TextField>(passwordField).obscureText, isTrue);
      await tester.enterText(
        find.widgetWithText(TextField, 'Username'),
        'alice',
      );
      await tester.enterText(passwordField, 'private-password');
      await tester.pump();
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Could not sign in. Please try again.'), findsOneWidget);
      expect(find.textContaining('server leaked'), findsNothing);
      expect(find.textContaining('private-password'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a saved USDA key can be replaced or removed', (tester) async {
    var isSet = true;
    var clears = 0;
    final saved = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: FoodSourceAccessPanel(
                offUsername: null,
                usdaKeySet: isSet,
                onSignIn: (_, _) async {},
                onSignOut: () async {},
                onSaveUsdaKey: (key) async => saved.add(key),
                onClearUsdaKey: () async {
                  clears++;
                  setState(() => isSet = false);
                },
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Key saved'), findsOneWidget);
    final keyField = find.widgetWithText(TextField, 'USDA API key');
    expect(tester.widget<TextField>(keyField).controller!.text, isEmpty);
    await tester.enterText(keyField, 'replacement');
    await tester.pump();
    await tester.ensureVisible(find.text('Save key'));
    await tester.tap(find.text('Save key'));
    await tester.pumpAndSettle();
    expect(saved, ['replacement']);
    await tester.ensureVisible(find.text('Remove key'));
    await tester.tap(find.text('Remove key'));
    await tester.pumpAndSettle();
    expect(clears, 1);
    expect(find.text('Key saved'), findsNothing);
    expect(find.text('Remove key'), findsNothing);
  });

  testWidgets(
    'USDA key starts empty, is obscured and is cleared after saving',
    (tester) async {
      final saved = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FoodSourceAccessPanel(
                offUsername: null,
                usdaKeySet: false,
                onSignIn: (_, _) async {},
                onSignOut: () async {},
                onSaveUsdaKey: (key) async => saved.add(key),
                onClearUsdaKey: () async {},
              ),
            ),
          ),
        ),
      );
      final keyField = find.widgetWithText(TextField, 'USDA API key');
      final input = tester.widget<TextField>(keyField);
      expect(input.obscureText, isTrue);
      expect(input.controller!.text, isEmpty);
      await tester.ensureVisible(find.text('Save key'));
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Save key'))
            .onPressed,
        isNull,
      );
      expect(saved, isEmpty);
      await tester.enterText(keyField, 'my-private-key');
      await tester.pump();
      await tester.ensureVisible(find.text('Save key'));
      await tester.tap(find.text('Save key'));
      await tester.pumpAndSettle();
      expect(saved, ['my-private-key']);
      expect(tester.widget<TextField>(keyField).controller!.text, isEmpty);
      expect(find.text('my-private-key'), findsNothing);
    },
  );

  testWidgets('shows the signed-in user and lets them sign out', (
    tester,
  ) async {
    String? username = 'alice';
    var signOuts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: FoodSourceAccessPanel(
                offUsername: username,
                usdaKeySet: false,
                onSignIn: (_, _) async {},
                onSignOut: () async {
                  signOuts++;
                  setState(() => username = null);
                },
                onSaveUsdaKey: (_) async {},
                onClearUsdaKey: () async {},
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.textContaining('alice'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Password'), findsNothing);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(signOuts, 1);
    expect(find.widgetWithText(TextField, 'Username'), findsOneWidget);
  });

  testWidgets('signs in with entered credentials and clears the password', (
    tester,
  ) async {
    String? username;
    String? password;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FoodSourceAccessPanel(
              offUsername: null,
              usdaKeySet: false,
              onSignIn: (user, secret) async {
                username = user;
                password = secret;
              },
              onSignOut: () async {},
              onSaveUsdaKey: (_) async {},
              onClearUsdaKey: () async {},
            ),
          ),
        ),
      ),
    );

    await tester.enterText(find.widgetWithText(TextField, 'Username'), 'alice');
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'secret',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(username, 'alice');
    expect(password, 'secret');
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'Password'))
          .controller!
          .text,
      isEmpty,
    );
  });
}
