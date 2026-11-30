import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import '../api/api_client.dart';
import '../api/endpoints.dart';
import '../i18n/locale_controller.dart';
import 'token_storage.dart';

import '../lockdown/volume_lock_service.dart';

class AuthService {
  final ApiClient _api = ApiClient();
  final DeviceInfoPlugin _deviceInfo = DeviceInfoPlugin();

  /**
   * Extract unique hardware fingerprint, device name (e.g. Xperia 1 III),
   * and device ID (e.g. SOG03) for 1-device lock and friendly identification.
   */
  Future<Map<String, String>> getDeviceDetails() async {
    String deviceName = '';
    String deviceId = '';
    String serialNumber = '';
    String androidVersion = '';

    try {
      deviceName = await VolumeLockService.getDeviceName();
      deviceId = await VolumeLockService.getDeviceId();
      final versionInfo = await VolumeLockService.getAndroidVersion();
      final release = versionInfo['release']?.toString() ?? '';
      final sdk = versionInfo['sdk_int']?.toString() ?? '';
      if (release.isNotEmpty) {
        androidVersion = sdk.isNotEmpty ? 'Android $release (API $sdk)' : 'Android $release';
      }
    } catch (_) {}

    try {
      if (Platform.isAndroid) {
        final androidInfo = await _deviceInfo.androidInfo;
        if (deviceId.isEmpty || deviceId == 'UNKNOWN') {
          deviceId = androidInfo.model.isNotEmpty ? androidInfo.model : androidInfo.device;
        }
        if (deviceName.isEmpty || deviceName == 'Android Device') {
          final brand = androidInfo.brand.isNotEmpty ? androidInfo.brand : androidInfo.manufacturer;
          deviceName = '$brand ${androidInfo.model}'.trim();
        }
        if (androidVersion.isEmpty) {
          androidVersion = 'Android ${androidInfo.version.release} (API ${androidInfo.version.sdkInt})';
        }
        // Avoid androidInfo.id (Build.ID firmware tag collides across identical models).
        // Prefer ANDROID_ID (unique per device + signing key on Android 8+) with secure install ID fallback.
        final nativeSerial = await VolumeLockService.getUniqueDeviceSerial();
        if (nativeSerial.length >= 8 && nativeSerial.toLowerCase() != '9774d56d682e549c') {
          serialNumber = 'AND-${nativeSerial.toUpperCase()}';
        }
      } else if (Platform.isIOS) {
        final iosInfo = await _deviceInfo.iosInfo;
        if (deviceName.isEmpty) deviceName = iosInfo.name.isNotEmpty ? iosInfo.name : 'iPhone / iPad';
        if (deviceId.isEmpty) deviceId = iosInfo.utsname.machine.isNotEmpty ? iosInfo.utsname.machine : 'iOS';
        if (androidVersion.isEmpty) androidVersion = 'iOS ${iosInfo.systemVersion}';
        final vendorId = iosInfo.identifierForVendor?.trim() ?? '';
        if (vendorId.isNotEmpty) {
          serialNumber = 'IOS-${vendorId.toUpperCase()}';
        }
      }
    } catch (_) {}

    if (serialNumber.isEmpty) {
      final installId = await TokenStorage.getOrCreateInstallationId();
      final prefix = Platform.isIOS ? 'IOS' : 'DEV';
      serialNumber = '$prefix-$installId';
    }

    return {
      'device_name': deviceName.isNotEmpty ? deviceName : (Platform.isIOS ? 'iPhone' : 'Android Device'),
      'device_id': deviceId.isNotEmpty ? deviceId : 'UNKNOWN',
      'serial_number': serialNumber,
      'android_version': androidVersion,
    };
  }

  /**
   * Extract unique hardware fingerprint or serial number for 1-device lock.
   */
  Future<String> getDeviceUniqueIdentifier() async {
    final details = await getDeviceDetails();
    return details['serial_number']!;
  }

  /**
   * Verify hardware identity or auto-bind current device to student session.
   */
  Future<Map<String, dynamic>> verifyDevice() async {
    final details = await getDeviceDetails();
    try {
      final response = await _api.post(
        ApiEndpoints.verifyDevice,
        data: {
          'serial_number': details['serial_number']!,
          'device_name': details['device_name']!,
          'device_id': details['device_id']!,
          'android_version': details['android_version'] ?? '',
        },
      );
      final data = response.data;
      if (data is Map<String, dynamic>) {
        if (data['status'] == 'success' && data['user'] != null) {
          final currentUser = await TokenStorage.getUser();
          if (currentUser != null && data['user'] is Map) {
            final updated = Map<String, dynamic>.from(currentUser);
            (data['user'] as Map).forEach((k, v) {
              updated[k.toString()] = v;
            });
            await TokenStorage.saveUser(updated);
          }
        }
        return data;
      }
      return {
        'status': 'error',
        'message': tr(
          'Respons verifikasi perangkat tidak valid.',
          'Invalid device verification response.',
        ),
      };
    } catch (e) {
      if (e is DioException) {
        final code = e.response?.statusCode;
        final resp = e.response?.data;
        final serverMsg = (resp is Map ? resp['message']?.toString() : null) ?? e.message;
        return {
          'status': 'error',
          'status_code': code,
          'message': code != null ? '[HTTP $code] ${serverMsg ?? e.type.name}' : '[${e.type.name}] ${serverMsg ?? e.toString()}',
        };
      }
      return {'status': 'error', 'message': e.toString()};
    }
  }

  /**
   * Unified Login for any role (Student, Teacher, Admin).
   * Automatically passes hardware device details and handles role-tailored session saving.
   */
  Future<Map<String, dynamic>> login({
    required String name,
    required String password,
    String? examToken,
  }) async {
    final details = await getDeviceDetails();
    final serialNumber = details['serial_number']!;
    final deviceName = details['device_name']!;
    final deviceId = details['device_id']!;
    final androidVersion = details['android_version'] ?? '';

    final response = await _api.post(
      ApiEndpoints.login,
      data: {
        'name': name.trim(),
        'password': password,
        'token': examToken?.trim(),
        'serial_number': serialNumber,
        'device_name': deviceName,
        'device_id': deviceId,
        'android_version': androidVersion,
      },
    );

    final data = response.data;
    if (data['status'] == 'success') {
      await TokenStorage.saveSession(
        token: data['token'],
        role: data['role'],
        user: data['user'],
        serialNumber: serialNumber,
      );
    }
    return data;
  }

  /**
   * Student Login with Username, Password, Exam Token, Serial Number, Device Name, and Device ID.
   */
  Future<Map<String, dynamic>> studentLogin({
    required String name,
    required String password,
    String? examToken,
  }) async {
    final details = await getDeviceDetails();
    final serialNumber = details['serial_number']!;
    final deviceName = details['device_name']!;
    final deviceId = details['device_id']!;
    final androidVersion = details['android_version'] ?? '';

    final response = await _api.post(
      ApiEndpoints.studentLogin,
      data: {
        'name': name.trim(),
        'password': password,
        'token': examToken?.trim(),
        'serial_number': serialNumber,
        'device_name': deviceName,
        'device_id': deviceId,
        'android_version': androidVersion,
      },
    );

    final data = response.data;
    if (data['status'] == 'success') {
      await TokenStorage.saveSession(
        token: data['token'],
        role: data['role'],
        user: data['user'],
        serialNumber: serialNumber,
      );
    }
    return data;
  }

  /**
   * Staff/Teacher Login.
   */
  Future<Map<String, dynamic>> teacherLogin({
    required String name,
    required String password,
  }) async {
    final response = await _api.post(
      ApiEndpoints.adminLogin,
      data: {
        'name': name.trim(),
        'password': password,
      },
    );

    final data = response.data;
    if (data['status'] == 'success') {
      await TokenStorage.saveSession(
        token: data['token'],
        role: data['role'],
        user: data['user'],
      );
    }
    return data;
  }

  /**
   * Logout and clear encrypted session.
   */
  Future<void> logout() async {
    try {
      await _api.post(ApiEndpoints.logout);
    } catch (_) {
      // Ignore network errors during logout
    }
    await TokenStorage.clear();
  }

  /**
   * Check if user is currently authenticated.
   */
  Future<bool> isLoggedIn() async {
    final token = await TokenStorage.getToken();
    return token != null && token.isNotEmpty;
  }
}
