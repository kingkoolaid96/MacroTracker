import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/core/format/numeric_policy.dart';

void main() {
  test('whole display truncates instead of rounding', () {
    expect(formatWhole(1.999999), '1');
    expect(formatWhole(-1.999999), '-1');
    expect(formatWhole(1e-10), '<1');
    expect(formatWhole(-1e-10), '>-1');
    expect(formatWhole(-0.5), '>-1');
    expect(formatWhole(0.5), '<1');
    expect(formatWhole(-1), '-1');
    expect(formatWhole(1), '1');
    expect(formatWhole(0), '0');
    expect(formatWhole(-0.0), '0');
    expect(formatWhole(1e21), '1000000000000000000000');
    expect(formatWhole(1.23e25), '12300000000000000000000000');
    expect(formatWhole(double.infinity), 'Infinity');
    expect(formatWhole(double.negativeInfinity), '-Infinity');
    expect(formatWhole(double.nan), 'NaN');
  });

  test('two decimal display truncates and strips zeroes', () {
    expect(formatTwoDecimals(1.239), '1.23');
    expect(formatTwoDecimals(1.2), '1.2');
    expect(formatTwoDecimals(1.0), '1');
    expect(formatTwoDecimals(0.009999), '<0.01');
    expect(formatTwoDecimals(0.01), '0.01');
    expect(formatTwoDecimals(1e-10), '<0.01');
    expect(formatTwoDecimals(-1.239), '-1.23');
    expect(formatTwoDecimals(-0.009), '>-0.01');
    expect(formatTwoDecimals(-1e-10), '>-0.01');
    expect(formatTwoDecimals(-0.01), '-0.01');
    expect(formatTwoDecimals(-0.0), '0');
    expect(formatTwoDecimals(1e21), '1000000000000000000000');
    expect(formatTwoDecimals(double.infinity), 'Infinity');
    expect(formatTwoDecimals(double.negativeInfinity), '-Infinity');
    expect(formatTwoDecimals(double.nan), 'NaN');
  });

  test('editable formats never use less-than markers', () {
    expect(editableWhole(0.9), '0');
    expect(editableWhole(-0.5), '0');
    expect(editableWhole(-0.0), '0');
    expect(editableWhole(-1.99), '-1');
    expect(editableTwoDecimals(0.009999), '0');
    expect(editableTwoDecimals(-0.009), '0');
    expect(editableTwoDecimals(-0.0), '0');
    expect(editableTwoDecimals(1.239), '1.23');
    expect(editableTwoDecimals(-0.019), '-0.01');
    expect(editableWhole(1e21), '1000000000000000000000');
    expect(editableTwoDecimals(double.nan), 'NaN');
  });

  test('whole input accepts only nonnegative ASCII integers', () {
    for (final value in ['0', '000', '42', '12345678901234567890']) {
      expect(isWholeInput(value), isTrue, reason: value);
    }
    for (final value in [
      '',
      '-1',
      '+1',
      '1.0',
      '1.',
      '.1',
      '1e2',
      ' 1',
      '1\n',
      '１',
      '1,000',
    ]) {
      expect(isWholeInput(value), isFalse, reason: value);
    }
  });

  test('two decimal input permits digits and up to two fractional digits', () {
    for (final value in [
      '0',
      '12',
      '00.12',
      '1.',
      '1.2',
      '1.23',
      '.5',
      '.05',
    ]) {
      expect(isTwoDecimalInput(value), isTrue, reason: value);
    }
    expect(isTwoDecimalInput('1${'0' * 309}'), isFalse);
    for (final value in [
      '',
      'Infinity',
      'NaN',
      '.123',
      '.',
      '-1',
      '+1',
      '1.234',
      '1e2',
      '1..2',
      ' 1',
      '1\n',
      '１',
      '1,2',
    ]) {
      expect(isTwoDecimalInput(value), isFalse, reason: value);
    }
  });
}
