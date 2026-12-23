# MacroTracker • Mark II

A lightweight Android rewrite in Kotlin and SQLite. This branch starts with the project scope and engineering guidelines. The Flutter app stays on main during development.

## First milestone

Build a daily log that works in airplane mode. Set goals, log food by grams, ounces or servings, edit a portion, and reopen the app to verify totals. A calorie-only entry leaves nutrients unknown. Preserve each entry's nutrition values when a saved food changes.

## Planned screens

- Today shows calories remaining, reorderable nutrient meters, optional fiber and daily meal groups.
- Food supports manual entry, recent foods, copying meals, Open Food Facts and USDA search.
- Weight records dated weigh-ins and displays a trend.
- Settings manages targets, food sources, and JSON backup and restore.

## Transition

Keep the two apps installable side by side during testing. Verify a copy of Mark I data against daily totals, meal groups, dates and weights before recommending migration. Keep the original data intact. Change the default branch only after parity testing and owner approval.

GPL-3.0-only. AI-assisted development.
