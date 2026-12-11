import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/generated/app_localizations.dart';

/// Android package of the official Lidl Plus app. Listed under `<queries>`
/// in the manifest — without it the package is invisible on Android 11+.
const kLidlPlusPackage = 'com.lidl.eci.lidlplus';

const _channel = MethodChannel('ch.olegbelov.lidl_gift_card/apps');

/// Starts the installed app [package] (its launcher activity). False when
/// it is not installed or could not be started.
Future<bool> launchApp(String package) async {
  try {
    return await _channel.invokeMethod<bool>('launchApp', {
          'package': package,
        }) ??
        false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

/// Opens the store listing of [package]. False when no store is installed.
Future<bool> openStore(String package) async {
  try {
    return await _channel.invokeMethod<bool>('openStore', {
          'package': package,
        }) ??
        false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

/// Opens Lidl Plus — coupons, receipts and the Lidl Plus card. Falls back to
/// its store listing when the app is missing, and says so when even that is
/// not possible.
Future<void> openLidlPlus(BuildContext context) async {
  if (await launchApp(kLidlPlusPackage)) return;
  if (await openStore(kLidlPlusPackage)) return;
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(AppLocalizations.of(context).lidlPlusNotInstalled)),
  );
}
