import 'package:ac_smartserve/shared/care_helpers.dart';
import 'package:flutter_test/flutter_test.dart';

// The plan editor shows RM but saves sen (RM15.00 = 1500). These
// checks make sure what the admin types is saved exactly.

void main() {
  test('RM text is read as sen', () {
    expect(parseRmToSen('15'), 1500);
    expect(parseRmToSen('15.5'), 1550);
    expect(parseRmToSen('15.50'), 1550);
    expect(parseRmToSen('RM 40'), 4000);
    expect(parseRmToSen('rm1,250.05'), 125005);
    expect(parseRmToSen(' 0 '), 0);
  });

  test('anything that is not an amount is refused', () {
    expect(parseRmToSen(''), isNull);
    expect(parseRmToSen('abc'), isNull);
    expect(parseRmToSen('-5'), isNull);
    expect(parseRmToSen('15.555'), isNull);
    expect(parseRmToSen('1.2.3'), isNull);
  });

  test('sen is shown as RM text and read back the same', () {
    for (final sen in [0, 100, 1500, 1550, 1505, 8000, 125005]) {
      expect(parseRmToSen(senToRmText(sen)), sen);
    }
    expect(senToRmText(1500), '15');
    expect(senToRmText(1550), '15.50');
  });
}
