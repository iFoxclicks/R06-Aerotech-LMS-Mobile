import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:location/location.dart' as loc;
import 'package:http/http.dart' as http;

/// Thrown with a message that is safe to show the teacher as-is.
class LocationException implements Exception {
  final String message;
  final bool openSettings; // true when only the OS settings can fix it
  LocationException(this.message, {this.openSettings = false});

  @override
  String toString() => message;
}

class LocationService {
  LocationService._();

  /// Returns `{lat, lng, accuracy, address}` — the exact shape the punch
  /// endpoints validate (lat/lng must be numbers). Address is best-effort and
  /// may be null; the punch still works without it.
  static Future<Map<String, dynamic>> getCurrentLocation() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      throw LocationException(
          "Location is turned off. Turn on GPS and try again.");
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw LocationException(
          'Location permission denied. Allow location access to punch in.');
    }
    if (permission == LocationPermission.deniedForever) {
      throw LocationException(
        'Location permission is blocked. Enable it for this app in your phone settings.',
        openSettings: true,
      );
    }

    Position pos;
    try {
      pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.best,
        timeLimit: const Duration(seconds: 20),
      );
    } on TimeoutException {
      throw LocationException(
          "Couldn't get a GPS fix in time. Step outside or near a window and try again.");
    } catch (_) {
      throw LocationException("Couldn't detect your location. Try again.");
    }

    // Android flags fake-GPS apps. Attendance is location-verified, so refuse.
    if (pos.isMocked) {
      throw LocationException(
          'Mock location detected. Turn off any fake-GPS app and try again.');
    }

    final address = await _reverseGeocode(pos.latitude, pos.longitude);
    return {
      'lat': pos.latitude,
      'lng': pos.longitude,
      'accuracy': pos.accuracy,
      'address': address,
    };
  }


  /// Call when a punch screen opens. Prompts the teacher (like the camera
  /// permission prompt) to turn on GPS and grant location access.
  /// Returns true only when location is ready to use.
  static Future<bool> ensureReady(BuildContext context) async {
    // 1. GPS switched off -> Android's own one-tap "Turn on device location"
    //    popup (no trip to Settings). Other platforms fall back to a dialog.
    if (!await Geolocator.isLocationServiceEnabled()) {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final on = await loc.Location().requestService();
        if (!on) return false;
      } else {
        if (!context.mounted) return false;
        final go = await _ask(context,
            title: 'Turn on location',
            message:
                'Location is off. Attendance needs your location to confirm you are at the college.',
            action: 'Open settings');
        if (go != true) return false;
        await Geolocator.openLocationSettings();
        try {
          await Geolocator.getServiceStatusStream()
              .firstWhere((s) => s == ServiceStatus.enabled)
              .timeout(const Duration(seconds: 90));
        } catch (_) {
          return false;
        }
      }
    }

    // 2. Permission -> system prompt, same as the camera one.
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      if (!context.mounted) return false;
      final go = await _ask(context,
          title: 'Allow location access',
          message:
              'Location permission is blocked for this app. Open settings and allow location to punch attendance.',
          action: 'Open settings');
      if (go == true) await Geolocator.openAppSettings();
      return false;
    }
    return permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always;
  }

  static Future<bool?> _ask(BuildContext context,
      {required String title,
      required String message,
      required String action}) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    );
  }

  static Future<void> openAppSettings() => Geolocator.openAppSettings();
  static Future<void> openLocationSettings() =>
      Geolocator.openLocationSettings();

  /// Same free OpenStreetMap lookup the web page uses. Never throws.
  static Future<String?> _reverseGeocode(double lat, double lng) async {
    try {
      final uri = Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lng');
      final res = await http.get(uri, headers: {
        'User-Agent': 'r06-lms-mobile',
      }).timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body);
      return data is Map ? data['display_name']?.toString() : null;
    } catch (_) {
      return null;
    }
  }
}