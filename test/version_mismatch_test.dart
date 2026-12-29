import 'package:flutter_test/flutter_test.dart';
import 'package:preferans/version_mismatch.dart';

void main() {
  test('only matching protocol and rule editions admit the client', () {
    expect(versionMismatches(2, 2, 1, 1), 0);
    expect(versionMismatches(1, 1, 65535, 65535), 0);
    expect(versionMismatches(2, 1, 1, 1), 1);
    expect(versionMismatches(2, 2, 1, 2), 1);
    expect(versionMismatches(65535, 1, 1, 65535), 2);
    expect(versionMismatches(2, 1, 1, 2) == 0, isFalse);
  });
}
