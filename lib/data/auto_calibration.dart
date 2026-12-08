import 'package:racewerkconfigurator/usb/adc.dart';

/// Dead zone kept at both ends by the auto calibration, as a fraction of the
/// measured travel (lowest to highest raw value). It makes sure 0 % and 100 %
/// are still reached when the sensor drifts a little (temperature, aging).
/// Being relative, it stays proportionate for pedals that only use a small
/// part of the sensor range.
const double autoCalibrationMarginFraction = 0.03;

/// Raw ADC distance the pedal has to move away from its starting position
/// before the auto calibration starts to write min/max values.
const int autoCalibrationStartThresholdRaw = 128;

class CalibrationRange {
  final int minValue;
  final int maxValue;

  const CalibrationRange(this.minValue, this.maxValue);

  @override
  bool operator ==(Object other) =>
      other is CalibrationRange &&
      other.minValue == minValue &&
      other.maxValue == maxValue;

  @override
  int get hashCode => Object.hash(minValue, maxValue);

  @override
  String toString() => 'CalibrationRange($minValue, $maxValue)';
}

/// Computes the min/max values (whole percent) from the lowest and highest
/// raw value seen during auto calibration.
///
/// The result always satisfies `0 <= min`, `max <= 100` and
/// `max - min >= 2`, which is what the min/max input fields require.
CalibrationRange autoCalibrationRange(int lowestRaw, int highestRaw) {
  final low = rawToPercent(lowestRaw);
  final high = rawToPercent(highestRaw);
  final margin = (high - low) * autoCalibrationMarginFraction;

  var minValue = (low + margin).round().clamp(0, 100);
  var maxValue = (high - margin).round().clamp(0, 100);

  if (maxValue - minValue < 2) {
    // Travel too small for the whole-percent resolution: use the smallest
    // valid range around the middle.
    final center = ((low + high) / 2).round().clamp(1, 99);
    minValue = center - 1;
    maxValue = center + 1;
  }
  return CalibrationRange(minValue, maxValue);
}
