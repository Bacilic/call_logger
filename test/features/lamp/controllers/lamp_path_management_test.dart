import 'package:call_logger/core/database/old_database/lamp_settings_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Η ρύθμιση διαδρομής της βάσης που διαβάζει η Λάμπα.
void main() {
  test('η διαδρομή της βάσης γράφεται και διαβάζεται ίδια', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final settings = LampSettingsStore();
    await settings.setReadPath('C:/read/lamp_read.db');

    expect(await settings.getReadPath(), 'C:/read/lamp_read.db');
  });
}
