import 'dart:async';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:dartusbhid/enumerate.dart';
import 'package:dartusbhid/open_device.dart';
import 'package:flutter/foundation.dart';
import 'package:racewerkconfigurator/usb/firmware_version.dart';

const int vendorId = 1155;
const int productId = 22353;
const int packetSize = 64;
const int serializedConfigLength = 556;

// Should be the same as in gcrdevice/UserCode/usb_hid_comm.h. Note that gcrdevice is in another repo.
enum HidReportIdDeviceToHost {
  currentJoystickValues(01),
  data(03),
  printDebugString(04);

  final int value;
  const HidReportIdDeviceToHost(this.value);
}

enum HidReportIdHostToDevice {
  command(02),
  data(03);

  final int value;
  const HidReportIdHostToDevice(this.value);
}

enum UsbHidCommands {
  ping(00),
  sendRawADCValues(01),
  sendConfigToHost(02),
  receiveConfigFromHost(03),
  sendFirmwareVersion(04);

  final int value;
  const UsbHidCommands(this.value);
}

/// Maximum time to wait for the response to a single command.
const Duration responseTimeout = Duration(seconds: 3);

/// Simple async mutex. Callers are served in FIFO order.
class _Lock {
  Future<void> _last = Future.value();

  Future<T> synchronized<T>(Future<T> Function() action) {
    final previous = _last;
    final completer = Completer<void>();
    _last = completer.future;
    return previous.then((_) => action()).whenComplete(completer.complete);
  }
}

/// This is the class to interact with the real USB device.
class GcrUsbHidDevice {
  late OpenUSBDevice device;
  bool simulated = true;
  int joystickvalscounter = 0;

  Uint8List simulatedSerializedConfig = Uint8List(0);

  /// Serializes all USB commands (request + response) so that e.g. the
  /// periodic polling of the raw values can not interleave with a config
  /// upload.
  final _Lock _lock = _Lock();

  GcrUsbHidDevice();

  Future<void> open() async {
    final devices = await enumerateDevices(productId, vendorId);
    if (devices.isEmpty) {
      throw Exception('No compatible game controller found');
    }
    device = await devices.first.open();
    simulated = false;
  }

  Future<void> close() {
    return _lock.synchronized(() async {
      if (simulated) {
        return;
      }
      simulated = true;
      try {
        await device.close();
      } finally {
        _shutdownIsolate();
      }
    });
  }

  /// dartusbhid runs every opened device in its own isolate, but its close()
  /// only calls hid_close() and leaves the isolate (and its ReceivePort)
  /// alive forever. Each reconnect would therefore leak one isolate. Any
  /// command the isolate does not handle makes it call Isolate.exit(), so we
  /// send one of those to terminate it.
  void _shutdownIsolate() {
    final port = ReceivePort();
    try {
      device.commandPort.send(USBIsolateCommand(
          port.sendPort, USBDeviceCommand.getFeatureReport, null, null));
    } catch (e) {
      debugPrint('Error shutting down USB isolate: $e');
    } finally {
      port.close();
    }
  }

  Future<Uint8List> waitForResponse(UsbHidCommands command) async {
    Uint8List response = Uint8List(0);
    int maxTries = 1000;
    final stopwatch = Stopwatch()..start();
    while (true) {
      if (maxTries <= 0 || stopwatch.elapsed > responseTimeout) {
        debugPrint('No valid response received');
        throw Exception('No valid response received');
      }
      maxTries--;

      final remaining = responseTimeout - stopwatch.elapsed;
      response = await device.readReport(
          max(1, min(remaining.inMilliseconds, 1000)));
      if (response.isEmpty) {
        // Timeout of readReport.
        continue;
      }

      if (response[0] == HidReportIdDeviceToHost.currentJoystickValues.value) {
        // This case is not used in this app. It is just used to tell windows about the current joystick values.
        joystickvalscounter++;
        if (joystickvalscounter % 500 == 0) {
          debugPrint('Current Joystick Values: ${response.sublist(1)}');
        }
      } else if (response[0] == HidReportIdDeviceToHost.data.value) {
        // This case has to be handled by the code calling this function.
        // debugPrint('Data: $response');
        if (response.length < 2 || response[1] != command.value) {
          // A late answer to an earlier command (e.g. one that timed out).
          // Drop it and keep waiting for the answer we are interested in.
          debugPrint('Ignoring response for unexpected command: '
              '${response.length >= 2 ? response[1] : '-'}');
          continue;
        }
        return response.sublist(2);
      } else if (response[0] == HidReportIdDeviceToHost.printDebugString.value) {
        // Print debug string
        debugPrint('Debug String: ${String.fromCharCodes(response.sublist(1))}');
      } else {
        debugPrint('Unknown response: $response');
      }
    }
  }

  Future<FirmwareData> getFirmwareInformation() =>
      _lock.synchronized(_getFirmwareInformation);

  Future<FirmwareData> _getFirmwareInformation() async {
    if (simulated) {
      return FirmwareData(DeviceId.unknown, 0, 0, 0);
    }
    const payLoadSize = packetSize - 2;

    final commandWrite = WriteBuffer();
    commandWrite.putUint8(HidReportIdHostToDevice.command.value); // Report ID (Send command)
    commandWrite.putUint8(UsbHidCommands.sendFirmwareVersion.value); // Read Config Command
    for (var j = 0; j < payLoadSize; j++) {
      commandWrite.putUint8(0x00);
    }
    final commandBytes = commandWrite.done();
    final command = commandBytes.buffer.asUint8List(commandBytes.offsetInBytes, commandBytes.lengthInBytes);
    assert (command.length == packetSize);
    await device.writeReport(command);


    final response = await waitForResponse(UsbHidCommands.sendFirmwareVersion);
    return FirmwareData.parse(response);
  }

  Future<Uint8List> sendPing(Uint8List payload) =>
      _lock.synchronized(() => _sendPing(payload));

  Future<Uint8List> _sendPing(Uint8List payload) async {
    if (simulated) {
      return payload;
    }
    final commandWrite = WriteBuffer();
    commandWrite.putUint8(HidReportIdHostToDevice.command.value); // Report ID (Send command)
    commandWrite.putUint8(UsbHidCommands.ping.value); // Ping Command
    commandWrite.putUint8List(payload.sublist(0, min(payload.length, packetSize - 2))); // Fill with zeros (padding)
    // Fill with 0xDE till length packetSize (padding)
    for (var i = 2 + payload.length; i < packetSize; i++) {
      commandWrite.putUint8(0xDE);
    }

    final commandBytes = commandWrite.done();
    final command = commandBytes.buffer.asUint8List(commandBytes.offsetInBytes, commandBytes.lengthInBytes);

    assert (command.length == packetSize);
    await device.writeReport(command);
    Uint8List response = await waitForResponse(UsbHidCommands.ping);
    return response;
  }

  Future<Int16List> receiveRawADCValues() =>
      _lock.synchronized(_receiveRawADCValues);

  Future<Int16List> _receiveRawADCValues() async {
    if (simulated) {
      return Int16List(10);
    }
    final commandWrite = WriteBuffer();
    commandWrite.putUint8(HidReportIdHostToDevice.command.value); // Report ID (Send command)
    commandWrite.putUint8(UsbHidCommands.sendRawADCValues.value); // Ping Command
    // Fill with 0x00 till length packetSize (padding)
    for (var i = 0; i < packetSize - 2; i++) {
      commandWrite.putUint8(0x00);
    }

    final commandBytes = commandWrite.done();
    final command = commandBytes.buffer.asUint8List(commandBytes.offsetInBytes, commandBytes.lengthInBytes);

    assert (command.length == packetSize);
    await device.writeReport(command);
    Uint8List response = await waitForResponse(UsbHidCommands.sendRawADCValues);

    // Convert to 16 bit values
    final Int16List adcValues = Int16List(10);
    for (var i = 0; i < 10; i++) {
      adcValues[i] = response[i * 2] + (response[i * 2 + 1] << 8);
    }
    return adcValues;
  }
  
  /// Uploads the config. The lock is held for the command and all data
  /// packets, so no other command can be interleaved.
  Future<void> sendSerializedConfig(Uint8List serializedConfig) =>
      _lock.synchronized(() => _sendSerializedConfig(serializedConfig));

  Future<void> _sendSerializedConfig(Uint8List serializedConfig) async {
    assert (serializedConfig.length == serializedConfigLength);
    if (simulated) {
      simulatedSerializedConfig = serializedConfig;
      return;
    }
    const payLoadSize = packetSize - 2;

    // Send command to write config
    final commandWrite = WriteBuffer();
    commandWrite.putUint8(HidReportIdHostToDevice.command.value); // Report ID (Send command)
    commandWrite.putUint8(UsbHidCommands.receiveConfigFromHost.value); // Write Config Command
    for (var j = 0; j < payLoadSize; j++) {
      commandWrite.putUint8(0x00);
    }
    final commandBytes = commandWrite.done();
    final command = commandBytes.buffer.asUint8List(commandBytes.offsetInBytes, commandBytes.lengthInBytes);
    assert (command.length == packetSize);
    await device.writeReport(command);

    // Send config
    for (var i = 0; i < serializedConfig.length; i += payLoadSize) {
      final commandWrite = WriteBuffer();
      commandWrite.putUint8(HidReportIdHostToDevice.data.value); // Report ID (Send command)
      commandWrite.putUint8(UsbHidCommands.receiveConfigFromHost.value); // Write Config Command
      final transportedPayloadBytes = min(payLoadSize, serializedConfig.length - i);
      commandWrite.putUint8List(serializedConfig.sublist(i, i + transportedPayloadBytes)); // Fill with zeros (padding)
      // Fill with 0x00 till length packetSize (padding)
      for (var j = transportedPayloadBytes; j < payLoadSize; j++) {
        commandWrite.putUint8(0x00);
      }

      final commandBytes = commandWrite.done();
      final command = commandBytes.buffer.asUint8List(commandBytes.offsetInBytes, commandBytes.lengthInBytes);

      assert (command.length == packetSize);
      await device.writeReport(command);
    }
  }

  Future<Uint8List> readSerializedConfig() =>
      _lock.synchronized(_readSerializedConfig);

  Future<Uint8List> _readSerializedConfig() async {
    if (simulated) {
      return simulatedSerializedConfig;
    }
    const payLoadSize = packetSize - 2;

    final commandWrite = WriteBuffer();
    commandWrite.putUint8(HidReportIdHostToDevice.command.value); // Report ID (Send command)
    commandWrite.putUint8(UsbHidCommands.sendConfigToHost.value); // Read Config Command
    for (var j = 0; j < payLoadSize; j++) {
      commandWrite.putUint8(0x00);
    }
    final commandBytes = commandWrite.done();
    final command = commandBytes.buffer.asUint8List(commandBytes.offsetInBytes, commandBytes.lengthInBytes);
    assert (command.length == packetSize);
    await device.writeReport(command);

    final configBufferWrite = WriteBuffer();
    for (var i = 0; i < serializedConfigLength; i += payLoadSize) {
      final response = await waitForResponse(UsbHidCommands.sendConfigToHost);
      configBufferWrite.putUint8List(response.sublist(0, min(response.length, serializedConfigLength - i)));
    }
    final configBufferBytes = configBufferWrite.done();
    final configBuffer = configBufferBytes.buffer.asUint8List(configBufferBytes.offsetInBytes, configBufferBytes.lengthInBytes);
    assert (configBuffer.length == serializedConfigLength);
    return configBuffer;
  }
}