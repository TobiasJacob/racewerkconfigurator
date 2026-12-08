import 'package:flutter_test/flutter_test.dart';
import 'package:racewerkconfigurator/data/auto_calibration.dart';
import 'package:racewerkconfigurator/usb/adc.dart';

void main() {
  test('full travel keeps a 3 % dead zone at both ends', () {
    expect(autoCalibrationRange(0, adcMax), const CalibrationRange(3, 97));
  });

  test('narrow travel (45..50 %) is not cut off at the top', () {
    final r = autoCalibrationRange(percentToRaw(45), percentToRaw(50));
    expect(r, const CalibrationRange(45, 50));
  });

  test('margin scales with the travel', () {
    // 20..80 % -> 60 points of travel -> 1.8 point margin.
    final r = autoCalibrationRange(percentToRaw(20), percentToRaw(80));
    expect(r, const CalibrationRange(22, 78));
  });

  test('tiny travel still yields a valid range', () {
    final r = autoCalibrationRange(percentToRaw(50), percentToRaw(50));
    expect(r.maxValue - r.minValue, 2);
    final edge = autoCalibrationRange(0, 10);
    expect(edge.minValue, greaterThanOrEqualTo(0));
    expect(edge.maxValue - edge.minValue, 2);
  });
}
