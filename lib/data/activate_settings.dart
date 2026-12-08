import 'package:flutter/material.dart';
import 'package:racewerkconfigurator/usb/usb_provider.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'settings_provider.dart';
import '../dialogs/ok_dialog.dart';
import '../i18n/languages.dart';
import '../usb/config_serialize.dart';

Future<void> activateSettings(BuildContext context, WidgetRef ref) async {
  final lang = Languages.of(context);
  final device = ref.read(usbProvider).maybeWhen(
        data: (data) => data.maybeMap(
          connected: (usbConn) => usbConn.device,
          orElse: () => null,
        ),
        orElse: () => null,
      );
  if (device == null) {
    showOkDialog(context, lang.error, lang.errorNotConnected);
    return;
  }
  try {
    final config = serializeConfig(ref.read(settingsProvider));
    // The device serializes this against the raw value polling, so the
    // upload can not be interleaved with other commands.
    await device.sendSerializedConfig(config);
    debugPrint('Config sent');
  } catch (e) {
    if (context.mounted) {
      showOkDialog(context, lang.error, lang.errorUploadProfile(e.toString()));
    }
  }
}
