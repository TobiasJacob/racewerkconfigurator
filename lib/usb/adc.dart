/// Full-scale value of the 12 bit ADC on the device.
///
/// Every conversion between raw ADC values and percentages goes through the
/// helpers below so that the display and the values sent to the device use
/// the same factor.
const int adcMax = 4095;

/// Converts a percentage (0..100) to a raw ADC value (0..[adcMax]).
int percentToRaw(int percent) {
  return (percent * adcMax / 100).round().clamp(0, adcMax);
}

/// Converts a raw ADC value to a percentage (0.0..100.0).
double rawToPercent(int raw) {
  return raw * 100 / adcMax;
}

/// Converts a raw ADC value to a whole percentage (0..100).
int rawToPercentInt(int raw) {
  return rawToPercent(raw).round().clamp(0, 100);
}
