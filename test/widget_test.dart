import 'package:flutter_test/flutter_test.dart';
import 'package:lolremote/lol/labels.dart';

void main() {
  test('formatSeconds', () {
    expect(formatSeconds(75.4), '1:15');
    expect(formatSeconds(null), '0:00');
  });

  test('gameflow labels', () {
    expect(gameflowLabel('InProgress'), 'In Game');
    expect(gameflowLabel('SomethingNew'), 'SomethingNew');
  });
}
