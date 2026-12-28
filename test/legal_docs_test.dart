import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The stores link to the copies at the top of the repository.
void main() {
  for (final (copy, asset) in [
    ('PRIVACY.md', 'assets/legal/privacy.md'),
    ('TERMS.md', 'assets/legal/terms.md'),
  ]) {
    test('$copy matches the text in the app', () {
      expect(
        File(copy).readAsStringSync(),
        File(asset).readAsStringSync(),
        reason: '$copy is stale. Copy it again: cp $asset $copy',
      );
    });
  }
}
