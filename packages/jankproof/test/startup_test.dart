// Runs without flutter_test's widget binding, like a real app's main():
// JankProof.wrap is called before runApp has created any binding.
import 'package:flutter/widgets.dart';
import 'package:jankproof/jankproof.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('wrap works before any binding exists', () {
    expect(JankProof.wrap(const SizedBox()), isA<Widget>());
    expect(WidgetsBinding.instance, isNotNull);
  });
}
