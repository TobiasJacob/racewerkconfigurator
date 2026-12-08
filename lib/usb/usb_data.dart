import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:flutter/foundation.dart';
import 'package:racewerkconfigurator/data/app_settings.dart';
import 'package:racewerkconfigurator/usb/adc.dart';
import 'package:racewerkconfigurator/usb/firmware_version.dart';

import 'gcr_device.dart';

part 'usb_data.freezed.dart';

@freezed
class UsbData with _$UsbData {
  @Assert('currentValues.length == 10')
  factory UsbData.connected({
    required List<int> currentValues,
    required FirmwareData firmwareData,
    required GcrUsbHidDevice device,
  }) = _UsbConnected;

  const factory UsbData.disconnected() = _UsbDisconnected;
  const factory UsbData.uninitialized() = _UsbUninitialized;
}

double parseValue(AppSettings appSettings, List<int> rawValues, int channelId) {
  if (appSettings.channelSettings[channelId].usage == ChannelUsage.none) {
    return 0;
  }

  final channel = appSettings.channelSettings[channelId];
  final val = rawToPercent(rawValues[channelId]);
  final range = channel.maxValue - channel.minValue;
  if (range <= 0) {
    return 0;
  }
  final calibratedVal = ((val - channel.minValue) / range).clamp(0.0, 1.0);
  if (channel.inverted) {
    return 1 - calibratedVal;
  }
  return calibratedVal;
}
