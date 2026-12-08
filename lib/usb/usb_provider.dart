import 'dart:math';

import 'package:flutter/material.dart';
import 'package:racewerkconfigurator/usb/firmware_version.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'gcr_device.dart';
import 'usb_data.dart';

const simulate = true;

Stream<UsbData> realUsbProvider(ref) async* {
    var state = const UsbData.disconnected();
    while (true) {
      await state.map(
        connected: (connected) async {
          try {
            final currentValues = await connected.device.receiveRawADCValues();
            state = UsbData.connected(currentValues: currentValues, firmwareData: connected.firmwareData, device: connected.device);
          } catch (e) {
            state = const UsbData.disconnected();
            try {
              await connected.device.close();
            } catch (e) {
              debugPrint("Error closing device: $e");
            }
            debugPrint("Error reading values: $e");
          }
        },
        disconnected: (disconnected) async {
          GcrUsbHidDevice device = GcrUsbHidDevice();
          try {
            await device.open();
            final firmwareData = await device.getFirmwareInformation();
            final currentValues = await device.receiveRawADCValues();
            state = UsbData.connected(currentValues: currentValues, firmwareData: firmwareData, device: device);
          } catch (e) {
            debugPrint("Error opening device: $e");
            // The device may have been opened before the handshake failed.
            // Close it, otherwise every retry leaks a HID handle and an isolate.
            try {
              await device.close();
            } catch (e) {
              debugPrint("Error closing device: $e");
            }
          }
        },
        uninitialized: (value) {
          throw Exception(
              "Error, state uninitialized should not happen in this loop");
        },
      );
      yield state;
      // Poll fast while connected, but do not hammer the USB enumeration
      // (which spawns an isolate each time) while no device is present.
      final connected = state.maybeMap(connected: (_) => true, orElse: () => false);
      await Future.delayed(Duration(milliseconds: connected ? 20 : 500));
    }
}

Stream<UsbData> simulatedUsbProvider(ref) async* {
    var state = const UsbData.disconnected();
    Random random = Random();

    while (true) {
      state = state.maybeMap(
          connected: (connected) {
            final newValues = List<int>.empty(growable: true);
            for (var i = 0; i < connected.currentValues.length; i++) {
              var newVal = connected.currentValues[i] +
                  (random.nextDouble() - 0.5) * 100;

              newVal += (4096 / 2 - newVal) * 0.002;
              newValues.add(max(min(newVal.round(), 4096), -4096));
            }
            return UsbData.connected(currentValues: newValues, firmwareData: FirmwareData(DeviceId.gcrboard1, 3, 1, 1), device: connected.device);
          },
          orElse: () =>
              UsbData.connected(currentValues: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0], firmwareData: FirmwareData(DeviceId.gcrboard1, 3, 1, 1), device: GcrUsbHidDevice()));
      yield state;
      await Future.delayed(const Duration(milliseconds: 100));
    }
}

final usbProvider = StreamProvider<UsbData>(realUsbProvider);
