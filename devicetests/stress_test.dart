/// Hardware test for the USB fixes. Needs a connected box.
/// Run with `flutter run -d windows -t devicetests/stress_test.dart`
///
/// Non-destructive: it reads the config currently stored on the box and only
/// ever uploads that same config again.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:racewerkconfigurator/usb/gcr_device.dart';

void log(String s) => stdout.writeln('[stress] $s');

double rssMb() => ProcessInfo.currentRss / (1024 * 1024);

bool sameBytes(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Open/close the device [cycles] times. With [oldClose] the device is closed
/// the way it was before the fix (hid_close only, isolate stays alive).
Future<void> reconnectCycles(int cycles, {required bool oldClose}) async {
  final before = rssMb();
  for (var i = 0; i < cycles; i++) {
    final d = GcrUsbHidDevice();
    await d.open();
    await d.getFirmwareInformation();
    if (oldClose) {
      d.simulated = true;
      await d.device.close();
    } else {
      await d.close();
    }
  }
  // Give exiting isolates a moment to be torn down.
  await Future.delayed(const Duration(seconds: 2));
  log('${oldClose ? "OLD" : "NEW"} close: $cycles reconnects, RSS '
      '${before.toStringAsFixed(1)} -> ${rssMb().toStringAsFixed(1)} MB '
      '(+${(rssMb() - before).toStringAsFixed(1)} MB)');
}

Future<void> run() async {
  var failures = 0;
  final device = GcrUsbHidDevice();
  await device.open();
  final fw = await device.getFirmwareInformation();
  log('Connected: $fw');

  // --- Backup of the config on the box --------------------------------------
  final original = await device.readSerializedConfig();
  log('Read original config (${original.length} bytes)');

  // --- #2: upload while polling at full speed ------------------------------
  var polls = 0, pollErrors = 0, uploadErrors = 0;
  var stopPolling = false;
  final poller = () async {
    while (!stopPolling) {
      try {
        await device.receiveRawADCValues();
        polls++;
      } catch (e) {
        pollErrors++;
        log('poll error: $e');
      }
    }
  }();
  const uploads = 50;
  for (var i = 0; i < uploads; i++) {
    try {
      await device.sendSerializedConfig(original);
    } catch (e) {
      uploadErrors++;
      log('upload error: $e');
    }
  }
  stopPolling = true;
  await poller;
  final readBack = await device.readSerializedConfig();
  final intact = sameBytes(original, readBack);
  log('#2 lock: $uploads uploads during $polls polls, '
      'upload errors $uploadErrors, poll errors $pollErrors, '
      'config intact on box: $intact');
  if (uploadErrors > 0 || pollErrors > 0 || !intact) failures++;

  // --- #1: no answer must time out instead of hanging ----------------------
  final sw = Stopwatch()..start();
  try {
    // Nothing was sent, so no data report for this command will ever arrive.
    await device.waitForResponse(UsbHidCommands.ping)
        .timeout(const Duration(seconds: 15));
    log('#1 timeout: UNEXPECTED answer');
    failures++;
  } on TimeoutException {
    log('#1 timeout: FAILED, still waiting after 15 s (hang)');
    failures++;
  } catch (e) {
    log('#1 timeout: gave up after ${sw.elapsedMilliseconds} ms with "$e"');
    if (sw.elapsed > const Duration(seconds: 5)) failures++;
  }

  // Device still usable afterwards?
  try {
    final v = await device.receiveRawADCValues();
    log('Still responsive after timeout, raw values: $v');
  } catch (e) {
    log('Not responsive after timeout: $e');
    failures++;
  }
  await device.close();

  // --- Leak: reconnects ------------------------------------------------------
  await reconnectCycles(150, oldClose: false);
  await reconnectCycles(150, oldClose: false);
  await reconnectCycles(150, oldClose: false);
  await reconnectCycles(150, oldClose: true);

  // --- Safety: make sure the box still holds the original config ------------
  final check = GcrUsbHidDevice();
  await check.open();
  var finalCfg = await check.readSerializedConfig();
  if (!sameBytes(original, finalCfg)) {
    log('Config differs at the end, restoring original');
    await check.sendSerializedConfig(original);
    finalCfg = await check.readSerializedConfig();
    failures++;
  }
  log('Box config equals original at end: ${sameBytes(original, finalCfg)}');
  await check.close();

  log(failures == 0 ? 'RESULT: PASS' : 'RESULT: $failures FAILURE(S)');
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(home: Scaffold(body: Center(child: Text('USB stress test running...')))));
  run().catchError((Object e, StackTrace st) {
    log('CRASH: $e\n$st');
  }).whenComplete(() {
    exit(0);
  });
}
