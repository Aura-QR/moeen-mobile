import 'package:flutter_test/flutter_test.dart';
import 'package:moean/core/utils/ministry_email.dart';

void main() {
  test('detects ministry addresses', () {
    expect(isMinistryEmail('t123@moe.gov.sa'), isTrue);
    expect(isMinistryEmail(' T123@MOE.GOV.SA '), isTrue);
  });

  test('rejects other or missing addresses', () {
    expect(isMinistryEmail('a@gmail.com'), isFalse);
    expect(isMinistryEmail(null), isFalse);
    expect(isMinistryEmail(''), isFalse);
  });
}
