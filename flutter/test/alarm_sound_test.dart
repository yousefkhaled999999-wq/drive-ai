import 'package:drive_guard_ai/services/alarm_sound.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => AlarmSound.volume.value = AlarmSound.defaultVolume);

  test('volume defaults to 85% when nothing is saved', () async {
    SharedPreferences.setMockInitialValues({});
    await AlarmSound.load();
    expect(AlarmSound.volume.value, 0.85);
  });

  test('volume is saved and read back', () async {
    SharedPreferences.setMockInitialValues({});
    await AlarmSound.setVolume(0.7);
    AlarmSound.volume.value = AlarmSound.defaultVolume;
    await AlarmSound.load();
    expect(AlarmSound.volume.value, 0.7);
  });

  test('volume never goes below 60% or above 100%', () async {
    SharedPreferences.setMockInitialValues({'alert_volume': 0.1});
    await AlarmSound.load();
    expect(AlarmSound.volume.value, 0.6);
    await AlarmSound.setVolume(1.5);
    expect(AlarmSound.volume.value, 1.0);
  });
}
