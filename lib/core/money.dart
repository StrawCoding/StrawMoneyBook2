/// Money, amount expressions and posting signs. Behaviour matches SMB v1.7.8.
library;

/// Error carrying the user-facing message (kept identical to SMB for parity).
class CoreError implements Exception {
  CoreError(this.message);
  final String message;
  @override
  String toString() => message;
}

const int int64Max = 9223372036854775807;
const int int64Min = -9223372036854775807 - 1;

/// Sums clamp at the 64-bit limits instead of wrapping.
int satAdd(int a, int b) {
  final sum = a + b;
  if (a > 0 && b > 0 && sum < 0) return int64Max;
  if (a < 0 && b < 0 && sum >= 0) return int64Min;
  return sum;
}

/// `-v` that never overflows.
int satNeg(int v) => v == int64Min ? int64Max : -v;
int satAbs(int v) => v < 0 ? satNeg(v) : v;

/// JavaScript `Math.round` (ties toward +infinity), which is what SMB does.
double jsRound(double x) {
  final floored = x.floorToDouble();
  return (x - floored) >= 0.5 ? floored + 1 : floored;
}

abstract final class Minor {
  static int normalize(num? value) {
    if (value == null || !value.isFinite) throw CoreError('amountMinor 必須為有效數字');
    final r = jsRound(value.toDouble());
    if (r.abs() >= 9.0e18) throw CoreError('amountMinor 超出範圍');
    return r.toInt();
  }

  static int absolute(num? value) => normalize(value).abs();
  static int negate(num? value) => -normalize(value);

  static int assertNonNegative(num? value) {
    if (value == null || !value.isFinite || value != value.truncateToDouble() || value < 0) {
      throw CoreError('amountMinor 必須為大於或等於 0 的數字');
    }
    return value.toInt();
  }

  static int assertPositive(num? value) {
    if (value == null || !value.isFinite || value != value.truncateToDouble() || value <= 0) {
      throw CoreError('amountMinor 必須為大於 0 的數字');
    }
    return value.toInt();
  }

  /// Returns the raw number unchanged, as SMB `assertNonZeroMinor` does.
  static double assertNonZero(num? value) {
    if (value == null || !value.isFinite || value == 0) {
      throw CoreError('adjustment amountMinor 不能為 0');
    }
    return value.toDouble();
  }

  /// 1 major unit = 100 minor units.
  static int fromMajor(num major) => normalize(major * 100);
}

/// Safe arithmetic for amount fields. Port of SMB `evaluateAmountExpression`.
abstract final class AmountExpression {
  static final _allowed = RegExp(r'^[0-9.+\-*/]+$');
  static final _token = RegExp(r'[0-9][0-9.]*|[+\-*/]|\.');

  static double? evaluate(String? input) {
    final clean = (input ?? '').trim();
    if (clean.isEmpty || !_allowed.hasMatch(clean)) return null;
    final nums = <double>[];
    final ops = <String>[];
    var expectNumber = true;
    for (final m in _token.allMatches(clean)) {
      final t = m[0]!;
      final isNumber = t.codeUnitAt(0) >= 48 && t.codeUnitAt(0) <= 57;
      if (isNumber != expectNumber) return null;
      if (isNumber) {
        final value = _parsePrefix(t);
        if (value == null || !value.isFinite) return null;
        nums.add(value);
      } else {
        if (t == '.') return null;
        ops.add(t);
      }
      expectNumber = !expectNumber;
    }
    if (nums.isEmpty || expectNumber) return null;

    var i = 0;
    while (i < ops.length) {
      if (ops[i] == '*' || ops[i] == '/') {
        if (ops[i] == '/' && nums[i + 1] == 0) return null;
        nums[i] = ops[i] == '*' ? nums[i] * nums[i + 1] : nums[i] / nums[i + 1];
        nums.removeAt(i + 1);
        ops.removeAt(i);
      } else {
        i++;
      }
    }
    var total = nums[0];
    for (var j = 0; j < ops.length; j++) {
      total = ops[j] == '+' ? total + nums[j + 1] : total - nums[j + 1];
    }
    if (!total.isFinite || total < 0) return null;
    return jsRound(total * 10000) / 10000;
  }

  /// JS `parseFloat` on digits and dots: "1.2.3" -> 1.2, "5." -> 5.
  static double? _parsePrefix(String text) {
    final m = RegExp(r'^[0-9]+(\.[0-9]+)?').firstMatch(text);
    return m == null ? null : double.parse(m[0]!);
  }

  /// Replaces UI operators and removes whitespace.
  static String normalizeSource(String? input) => (input ?? '')
      .replaceAll('×', '*')
      .replaceAll('÷', '/')
      .replaceAll('x', '*')
      .replaceAll('X', '*')
      .replaceAll(RegExp(r'\s'), '');
}

/// Posting sign rules (SMB `income-expense-policy.js`, `transfer-posting-policy.js`).
abstract final class Posting {
  static String _type(String? type) => (type ?? '').trim().toLowerCase();

  static int signedIncomeExpense(String? type, num? amountMinor) {
    final t = _type(type);
    switch (t) {
      case 'expense':
        Minor.assertNonNegative(amountMinor);
        return -Minor.absolute(amountMinor);
      case 'income':
        Minor.assertNonNegative(amountMinor);
        return Minor.absolute(amountMinor);
      case 'adjustment':
        return Minor.normalize(Minor.assertNonZero(amountMinor));
      default:
        throw CoreError('不支援的收支類型: ${t.isEmpty ? '(empty)' : t}');
    }
  }

  static int signedManualUpdate(String? type, num? amountMinor) {
    final t = _type(type);
    Minor.assertNonNegative(amountMinor);
    final magnitude = Minor.absolute(amountMinor);
    if (t == 'expense') return -magnitude;
    if (t == 'income') return magnitude;
    throw CoreError('不支援的更新類型: ${t.isEmpty ? '(empty)' : t}');
  }
}

/// The source leg carries any add-on fee; the destination leg may differ (FX).
class TransferLegs {
  TransferLegs._(this.amountMinor, this.sourceExtraMinor, this.outAmountMinor, this.toAmountMinor);
  final int amountMinor, sourceExtraMinor, outAmountMinor, toAmountMinor;

  static TransferLegs make(num? amountMinor, {num? sourceExtraMinor, num? toAmountMinor}) {
    final amount = Minor.absolute(amountMinor);
    final extra = sourceExtraMinor != null && sourceExtraMinor.isFinite ? Minor.normalize(sourceExtraMinor) : 0;
    if (amount + extra <= 0) throw CoreError('轉出金額（含附加項目）需大於 0');
    final to = toAmountMinor != null && toAmountMinor.isFinite && toAmountMinor > 0
        ? Minor.normalize(toAmountMinor)
        : amount;
    return TransferLegs._(amount, extra, -(amount + extra), to);
  }
}

/// Loan posting signs: lending moves cash out, borrowing moves cash in.
abstract final class LoanPolicy {
  static const overpaymentMessage = '還款金額不可大於借貸剩餘金額';
  static int openPrincipal(bool isLend, num? principalMinor) {
    final p = Minor.assertPositive(principalMinor);
    return isLend ? -p : p;
  }

  static int repaymentPrincipal(bool isLend, num? componentMinor) {
    final a = Minor.absolute(componentMinor);
    return isLend ? a : -a;
  }
}
