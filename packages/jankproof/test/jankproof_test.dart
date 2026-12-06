import 'package:flutter_test/flutter_test.dart';
import 'package:jankproof/jankproof.dart';

void main() {
  test('protocol version is set', () {
    expect(jankProofProtocolVersion, greaterThan(0));
  });
}
