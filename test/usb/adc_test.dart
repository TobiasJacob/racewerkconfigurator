import 'package:flutter_test/flutter_test.dart';
import 'package:racewerkconfigurator/data/app_settings.dart';
import 'package:racewerkconfigurator/usb/adc.dart';
import 'package:racewerkconfigurator/usb/usb_data.dart';

void main() {
  test('percent <-> raw conversion uses the same factor', () {
    expect(percentToRaw(0), 0);
    expect(percentToRaw(100), adcMax);
    expect(rawToPercentInt(adcMax), 100);
    for (var p = 0; p <= 100; p++) {
      expect(rawToPercentInt(percentToRaw(p)), p);
    }
  });

  test('parseValue is clamped to 0..1', () {
    var settings = AppSettings.empty();
    final channel = settings.channelSettings[0]
        .updateChannelUsage(ChannelUsage.values.last)
        .updateMinMaxValue(20, 80);
    settings = settings.updateChannel(0, channel);
    final values = List<int>.filled(10, 0);

    values[0] = 0;
    expect(parseValue(settings, values, 0), 0.0);
    values[0] = adcMax;
    expect(parseValue(settings, values, 0), 1.0);
    values[0] = percentToRaw(50);
    expect(parseValue(settings, values, 0), closeTo(0.5, 0.01));
  });
}
