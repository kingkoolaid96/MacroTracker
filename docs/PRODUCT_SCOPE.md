# Product scope and acceptance criteria

## Product constraints

- Standalone Flutter app in this repository; OpenNutriTracker remains a separate donor checkout.
- GPL-3.0-only app license; preserve license notices and attribute any copied donor code.
- No account, name, age, sex, height, or other profile data is required.
- Prefer local storage and on-device processing for user-entered records and label OCR.

## Daily dashboard

- The semicircle ring represents only calories consumed versus the user's editable daily calorie goal.
- The user can choose whether to show each of Fiber, Protein, Fat, and Carbohydrates.
- Each displayed meter compares consumed grams with a separately editable gram target. It is never a calorie percentage.
- Meter visibility, targets, and calorie goal persist across app restarts.

## Food and calorie logging

- A food log entry has a food name/description, serving amount, calories, and optional nutrient amounts.
- Foods can be found through Open Food Facts and USDA/FoodData Central, or entered manually.
- Open Food Facts search requires the user to sign in to their account in the app; USDA search requires their own API key. Manual entry works without either.
- A calorie-only quick add creates an editable log entry, contributes to the calorie total and ring, and does not affect nutrient totals.
- Users can inspect, edit, and remove logged entries.
- Missing nutrient values remain unknown; they must not be presented as measured zeroes.

## Weight history

- The user can enter weight with a date and review a chronological graph.
- Weight tracking requires no profile setup.

## Nutrition label scan

- The camera/photo flow extracts candidate label text and values into the same editable manual-food form.
- The user reviews and confirms all parsed values before the food is saved.
- OCR failure or uncertain parsing leaves manual entry available; no image upload to a model is required.

## Initial vertical slices

1. App shell, local settings, editable calorie goal, and calorie-only quick add.
2. Selectable gram-based nutrient meters and food-entry totals.
3. Manual food entry and daily log editing.
4. Open Food Facts + USDA/FoodData Central search.
5. Dated weight logging and graph.
6. On-device label OCR with confirm-before-save.

## Data and calculation invariants

- Daily calories = sum of logged food calories + calorie-only additions.
- Daily nutrient totals = sum of known nutrient amounts from logged foods only.
- Calorie-only additions never change nutrient totals.
- Calorie and nutrient targets are independent user-entered values.
- No target or meter is derived from the calorie goal.
