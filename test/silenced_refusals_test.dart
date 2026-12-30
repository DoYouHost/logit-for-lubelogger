import 'package:app_guards/app_guards.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('leaving a screen does not silence the outcome of its action', () {
    final offenders = silencedRefusals(tellers: ['messenger.snack']);
    expect(
      offenders,
      isEmpty,
      reason:
          'take the messenger before the request and use it whether or not the '
          'widget is still mounted:\n${offenders.join('\n')}',
    );
  });
}
