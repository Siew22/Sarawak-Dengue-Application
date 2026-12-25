import 'package:flutter_test/flutter_test.dart';
import 'package:sarawak_dengue_app/main.dart';

void main() {
  test('SarawakDengueApp initializes with session flag', () {
    const app = SarawakDengueApp(hasSession: false);
    expect(app.hasSession, isFalse);
  });
}