import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import '../../config/app_config.dart';
import '../../core/auth/auth_service.dart';
import '../../core/i18n/locale_controller.dart';

class LoginController extends ChangeNotifier {
  final AuthService _auth = AuthService();

  bool _isLoading = false;
  String? _errorMessage;
  String? _userRole;

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  String? get userRole => _userRole;
  bool get isTeacherMode => _userRole == 'teacher' || _userRole == 'school_admin' || _userRole == 'super_admin';

  void clearError() {
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }

  void setError(String message) {
    _errorMessage = message;
    notifyListeners();
  }

  Future<bool> login({
    required String name,
    required String password,
    String? token,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final res = await _auth.login(name: name, password: password, examToken: token);
      _userRole = res['role'];
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _isLoading = false;
      _errorMessage = _parseError(e);
      notifyListeners();
      return false;
    }
  }

  String _parseError(dynamic error) {
    if (error is DioException) {
      final responseData = error.response?.data;
      if (responseData is Map) {
        // Handle validation errors map
        final errorsMap = responseData['errors'];
        if (errorsMap is Map && errorsMap.isNotEmpty) {
          final firstKey = errorsMap.keys.first;
          final firstVal = errorsMap[firstKey];
          if (firstVal is List && firstVal.isNotEmpty) {
            return _translateAuthMessage(firstVal.first.toString());
          } else if (firstVal is String && firstVal.isNotEmpty) {
            return _translateAuthMessage(firstVal);
          }
        }

        final msg = responseData['message']?.toString() ?? responseData['error']?.toString();
        if (msg != null && msg.trim().isNotEmpty) {
          return _translateAuthMessage(msg.trim());
        }
      }

      final statusCode = error.response?.statusCode;
      if (statusCode == 401) {
        return tr(
          'Nama pengguna atau kata sandi salah. Silakan periksa kembali.',
          'Incorrect username or password. Please check and try again.',
        );
      }
      if (statusCode == 403) {
        return tr(
          'Akun Anda tidak memiliki izin akses atau dinonaktifkan.',
          'Your account does not have access permission or is disabled.',
        );
      }
      if (statusCode == 422) {
        return tr(
          'Format data tidak valid. Periksa isian nama pengguna dan kata sandi.',
          'Invalid data format. Please check your username and password.',
        );
      }
      if (statusCode == 429) {
        return tr(
          'Terlalu banyak percobaan login. Silakan tunggu beberapa saat.',
          'Too many login attempts. Please wait a moment.',
        );
      }
      if (statusCode != null && statusCode >= 500) {
        return tr(
          'Terjadi kendala pada server (Error $statusCode). Hubungi admin sekolah.',
          'Server error occurred (Error $statusCode). Contact your school admin.',
        );
      }

      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.connectionError ||
          error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.receiveTimeout) {
        return tr(
          'Gagal terhubung ke server ujian (${AppConfig.baseUrl}). Periksa Wi-Fi atau IP server.',
          'Failed to connect to exam server (${AppConfig.baseUrl}). Check Wi-Fi or server IP.',
        );
      }
    } else if (error is Exception) {
      return _translateAuthMessage(error.toString());
    }
    return tr(
      'Gagal masuk: Nama pengguna atau kata sandi salah.',
      'Sign-in failed: Incorrect username or password.',
    );
  }

  String _translateAuthMessage(String msg) {
    final lower = msg.toLowerCase();
    if (lower.contains('device mismatch') || lower.contains('terkunci ke hp lain') || lower.contains('device bound')) {
      return tr(
        'Perangkat Tidak Cocok: Akun ini sudah terkunci ke HP lain.',
        'Device Mismatch: This account is already bound to another phone.',
      );
    }
    if (lower.contains('invalid credentials') || lower.contains('tidak sesuai') || lower.contains('salah') || lower.contains('unauthenticated')) {
      return tr(
        'Nama pengguna atau kata sandi salah. Silakan periksa kembali.',
        'Incorrect username or password. Please check and try again.',
      );
    }
    if (lower.contains('invalid exam access token') || lower.contains('token tidak valid') || lower.contains('token ujian')) {
      return tr(
        'Token ujian tidak valid atau sudah kedaluwarsa.',
        'Exam token is invalid or has expired.',
      );
    }
    if (lower.contains('inactive') || lower.contains('nonaktif') || lower.contains('disabled')) {
      return tr(
        'Akun Anda sedang dinonaktifkan. Hubungi admin sekolah.',
        'Your account is currently disabled. Contact your school admin.',
      );
    }
    if (lower.contains('throttle') || lower.contains('too many requests') || lower.contains('terlalu banyak')) {
      return tr(
        'Terlalu banyak percobaan login. Silakan tunggu beberapa saat.',
        'Too many login attempts. Please wait a moment.',
      );
    }
    if (lower.contains('connection') || lower.contains('socket') || lower.contains('host lookup') || lower.contains('unreachable')) {
      return tr(
        'Gagal terhubung ke server ujian. Periksa koneksi Wi-Fi atau IP server.',
        'Failed to connect to exam server. Check your Wi-Fi or server IP.',
      );
    }
    if (lower.contains('timeout')) {
      return tr(
        'Batas waktu koneksi ke server habis. Silakan coba lagi.',
        'Connection to server timed out. Please try again.',
      );
    }
    if (!lower.contains('exception') && !lower.contains('error:') && !lower.contains('dioexception') && !lower.contains('stack trace')) {
      return msg;
    }
    return tr(
      'Gagal masuk: Nama pengguna atau kata sandi salah.',
      'Sign-in failed: Incorrect username or password.',
    );
  }
}
