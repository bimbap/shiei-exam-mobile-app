import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../config/app_config.dart';
import '../../config/routes.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/token_storage.dart';
import '../../core/i18n/locale_controller.dart';
import '../../core/update/app_update_service.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/widgets/app_exit_dialog.dart';
import '../../shared/widgets/app_notification.dart';
import '../../shared/widgets/language_selector_sheet.dart';
import '../../shared/widgets/shiei_brand_logo.dart';
import '../update/app_update_dialog.dart';
import 'login_controller.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _controller = LoginController();
  final _nameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    AppExitDialog.resetLock();
    _nameController.addListener(_onFieldChanged);
    _passwordController.addListener(_onFieldChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkLobbyAppVersion();
    });
  }

  Future<void> _checkLobbyAppVersion() async {
    try {
      final info = await AppUpdateService.instance.checkForUpdate();
      if (!mounted || info == null) return;
      if (AppUpdateService.instance.isForceUpdateRequired(info) || info.hasUpdate) {
        AppUpdateDialog.show(context, info);
      }
    } catch (_) {}
  }

  void _onFieldChanged() {
    if (_controller.errorMessage != null) {
      _controller.clearError();
    }
  }

  @override
  void dispose() {
    _nameController.removeListener(_onFieldChanged);
    _passwordController.removeListener(_onFieldChanged);
    _nameController.dispose();
    _passwordController.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _showServerSettingsDialog() {
    final serverController = TextEditingController(text: AppConfig.inputBaseUrl);
    final isDark = AppTheme.isDark(context);
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: isDark ? AppTheme.surfaceDark : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              width: 1.2,
            ),
          ),
          title: Row(
            children: [
              const Icon(Icons.dns_rounded, color: AppTheme.primaryGlow, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('Pengaturan Server', 'Server Settings'),
                  style: TextStyle(
                    color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(
                  'Tentukan URL backend Shiei Core / Shiei Panel sekolah Anda:',
                  'Enter your school Shiei Core / Shiei Panel backend URL:',
                ),
                style: TextStyle(
                  color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: serverController,
                onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                style: TextStyle(
                  color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  hintText: tr(
                    'Contoh: 192.168.1.100:8000 atau exam.sekolah.sch.id',
                    'e.g. 192.168.1.100:8000 or exam.school.edu',
                  ),
                  prefixIcon: const Icon(Icons.link_rounded, color: AppTheme.primaryGlow, size: 20),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                tr('Batal', 'Cancel'),
                style: TextStyle(
                  color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                ),
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: serverController,
              builder: (_, value, __) {
                final trimmedUrl = value.text.trim();
                final hasChanges =
                    trimmedUrl.isNotEmpty && trimmedUrl != AppConfig.inputBaseUrl.trim();
                return ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(90, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  onPressed: !hasChanges
                      ? null
                      : () async {
                final rawUrl = serverController.text.trim();
                Navigator.pop(ctx);

                if (rawUrl.isEmpty) {
                  if (context.mounted) {
                    AppNotification.show(
                      context,
                      title: tr('Pengaturan Database Gagal Tersimpan', 'Failed to Save Server Settings'),
                      subtitle: tr('Alamat URL server database tidak boleh kosong.', 'Server URL cannot be empty.'),
                      type: NotificationType.error,
                      duration: const Duration(milliseconds: 3200),
                    );
                  }
                  return;
                }

                final normalizedUrl = AppConfig.validateAndNormalizeServerUrl(rawUrl);
                if (normalizedUrl == null) {
                  if (context.mounted) {
                    AppNotification.show(
                      context,
                      title: tr('Alamat Server Ditolak', 'Server Address Rejected'),
                      subtitle: tr(
                        'Koneksi HTTP polos hanya diizinkan untuk IP jaringan lokal sekolah. Domain publik wajib HTTPS.',
                        'Plain HTTP is only allowed for local school network IPs. Public domains must use HTTPS.',
                      ),
                      type: NotificationType.error,
                      duration: const Duration(milliseconds: 4000),
                    );
                  }
                  return;
                }

                try {
                  if (normalizedUrl != AppConfig.baseUrl) {
                    await TokenStorage.clear();
                  }
                  AppConfig.setCustomBaseUrl(normalizedUrl);

                  // 1. First notification: server settings saved
                  if (context.mounted) {
                    AppNotification.show(
                      context,
                      title: tr('Pengaturan Database Berhasil Disimpan', 'Server Settings Saved'),
                      subtitle: AppConfig.baseUrl,
                      type: NotificationType.success,
                      duration: const Duration(milliseconds: 2500),
                    );
                  }
                } catch (_) {
                  if (context.mounted) {
                    AppNotification.show(
                      context,
                      title: tr('Pengaturan Database Gagal Tersimpan', 'Failed to Save Server Settings'),
                      subtitle: tr(
                        'Terjadi kegagalan saat menyimpan konfigurasi ke memori.',
                        'An error occurred while saving configuration to storage.',
                      ),
                      type: NotificationType.error,
                      duration: const Duration(milliseconds: 3200),
                    );
                  }
                  return;
                }

                // Wait briefly so user can read the first notification
                await Future.delayed(const Duration(milliseconds: 1800));

                // 2. Verify active connection to backend server & database
                try {
                  final res = await ApiClient().dio.get(
                    '/health',
                    options: Options(
                      sendTimeout: const Duration(seconds: 5),
                      receiveTimeout: const Duration(seconds: 5),
                    ),
                  );
                  if (res.statusCode == 200) {
                    if (context.mounted) {
                      AppNotification.show(
                        context,
                        title: tr('Koneksi Berhasil Tersambung', 'Connection Established'),
                        subtitle: tr(
                          'Database & backend terhubung aktif (${AppConfig.baseUrl})',
                          'Database & backend actively connected (${AppConfig.baseUrl})',
                        ),
                        type: NotificationType.success,
                        duration: const Duration(milliseconds: 3500),
                      );
                    }
                  } else {
                    throw Exception('Server returned ${res.statusCode}');
                  }
                } catch (_) {
                  if (context.mounted) {
                    AppNotification.show(
                      context,
                      title: tr('Koneksi Gagal Tersambung', 'Connection Failed'),
                      subtitle: tr(
                        'Pengaturan tersimpan, tapi server backend tidak merespons.',
                        'Settings saved, but the backend server did not respond.',
                      ),
                      type: NotificationType.error,
                      duration: const Duration(milliseconds: 3500),
                    );
                  }
                }
              },
                  child: Text(tr('Simpan', 'Save')),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showLoginHelpDialog() {
    final isDark = AppTheme.isDark(context);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? AppTheme.surfaceDark : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            width: 1.2,
          ),
        ),
        title: Row(
          children: [
            const Icon(Icons.help_outline_rounded, color: AppTheme.primaryGlow, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tr('Bantuan Masuk', 'Sign-In Help'),
                style: TextStyle(
                  color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Panduan masuk ke sistem ujian Shiei Exam:',
                'Guide to signing in to Shiei Exam:',
              ),
              style: TextStyle(
                color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 14),
            _buildLoginHelpItem(
              icon: Icons.school_outlined,
              title: tr('Siswa / Peserta Ujian', 'Student / Examinee'),
              desc: tr(
                'Gunakan NISN atau nama pengguna yang diberikan oleh operator sekolah.',
                'Use the Student ID (NISN) or username provided by your school operator.',
              ),
              isDark: isDark,
            ),
            const SizedBox(height: 10),
            _buildLoginHelpItem(
              icon: Icons.badge_outlined,
              title: tr('Guru / Pengawas', 'Teacher / Proctor'),
              desc: tr(
                'Gunakan NIP atau nama pengguna guru yang terdaftar di Shiei Panel.',
                'Use the Staff ID (NIP) or teacher username registered on Shiei Panel.',
              ),
              isDark: isDark,
            ),
            const SizedBox(height: 10),
            _buildLoginHelpItem(
              icon: Icons.vpn_key_outlined,
              title: tr('Lupa Kata Sandi?', 'Forgot Password?'),
              desc: tr(
                'Hubungi pengawas atau operator sekolah untuk melakukan atur ulang kata sandi.',
                'Contact your exam proctor or school operator to reset your password.',
              ),
              isDark: isDark,
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Mengerti', 'Got It')),
          ),
        ],
      ),
    );
  }

  Widget _buildLoginHelpItem({
    required IconData icon,
    required String title,
    required String desc,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.surfaceCard : AppTheme.surfaceCardLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppTheme.borderSubtle : AppTheme.borderSubtleLight,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppTheme.primaryGlow, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  desc,
                  style: TextStyle(
                    color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                    fontSize: 11.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _submitLogin() async {
    final name = _nameController.text.trim();
    final password = _passwordController.text;

    if (name.isEmpty || password.isEmpty) {
      final msg = tr(
        'Silakan masukkan nama/username dan kata sandi.',
        'Please enter your username and password.',
      );
      _controller.setError(msg);
      AppNotification.showWarning(
        context,
        tr('Validasi Login', 'Sign-In Validation'),
        subtitle: msg,
      );
      return;
    }

    if (!AppConfig.hasCustomServerUrl) {
      _controller.setError(tr(
        'Server ujian belum diatur. Silakan atur server terlebih dahulu.',
        'Exam server is not configured yet. Please set the server URL first.',
      ));
      AppNotification.showWarning(
        context,
        tr('Server Belum Dikonfigurasi', 'Server Not Configured'),
        subtitle: tr(
          'Silakan klik ikon server di pojok kanan atas untuk mengatur alamat server ujian.',
          'Tap the server icon in the top-right corner to configure the exam server URL.',
        ),
      );
      return;
    }

    final success = await _controller.login(
      name: name,
      password: password,
    );

    if (success && mounted) {
      final role = _controller.userRole;
      if (role == 'teacher' || role == 'school_admin' || role == 'super_admin') {
        Navigator.of(context).pushReplacementNamed(AppRoutes.teacherMonitor);
      } else {
        Navigator.of(context).pushReplacementNamed(AppRoutes.examList);
      }
    } else if (!success && mounted) {
      AppNotification.showError(
        context,
        tr('Gagal Masuk', 'Sign-In Failed'),
        subtitle: _controller.errorMessage ??
            tr('Nama pengguna atau kata sandi salah.', 'Incorrect username or password.'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final isDark = AppTheme.isDark(context);
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            await AppExitDialog.show(context);
          },
          child: Scaffold(
            backgroundColor: AppTheme.background(context),
          appBar: AppBar(
            actions: [
              const Center(child: LanguageSwitchPill()),
              const SizedBox(width: 4),
              IconButton(
                icon: Icon(Icons.dns_outlined, color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight),
                tooltip: tr('Pengaturan Server', 'Server Settings'),
                onPressed: _showServerSettingsDialog,
              ),
              IconButton(
                icon: Icon(Icons.settings_outlined, color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight),
                tooltip: tr('Pengaturan Kiosk', 'Kiosk Settings'),
                onPressed: () => Navigator.of(context).pushNamed(AppRoutes.settings),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: SafeArea(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: Center(
                child: SingleChildScrollView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Official Horizontal Brand Lockup
                      const ShieiBrandLogo(
                        logoSize: 48,
                        fontSize: 26,
                        mainAxisAlignment: MainAxisAlignment.center,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        tr(
                          'Menjaga Integritas, Mengawal Kejujuran Ujian',
                          'Guarding Integrity, Upholding Exam Honesty',
                        ),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.primaryGlow,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                      ),
                      const SizedBox(height: 28),

                      // Double-Bezel Nested Outer Card
                      Container(
                        decoration: BoxDecoration(
                          color: isDark ? AppTheme.surfaceDark.withValues(alpha: 0.85) : Colors.white,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: isDark ? AppTheme.borderSubtle.withValues(alpha: 0.7) : const Color(0xFFE2E8F0)),
                          boxShadow: [
                            BoxShadow(
                              color: isDark ? Colors.black.withValues(alpha: 0.35) : Colors.black.withValues(alpha: 0.06),
                              blurRadius: 30,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Error Banner with Full Light/Dark Mode Contrast Support
                            if (_controller.errorMessage != null)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                margin: const EdgeInsets.only(bottom: 18),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? AppTheme.dangerDark.withValues(alpha: 0.35)
                                      : const Color(0xFFFEF2F2), // Light Mode: clean soft Red-50
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isDark
                                        ? AppTheme.dangerRed.withValues(alpha: 0.5)
                                        : const Color(0xFFFECACA), // Light Mode: crisp Red-200 border
                                    width: 1.2,
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      Icons.error_outline_rounded,
                                      color: isDark ? AppTheme.dangerRed : const Color(0xFFDC2626), // Light Mode: Red-600
                                      size: 19,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        _controller.errorMessage!,
                                        style: TextStyle(
                                          color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B), // Light Mode: high-contrast deep Red-800
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                            // Field: Username / NISN / NIP
                            TextField(
                              controller: _nameController,
                              onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                              textInputAction: TextInputAction.next,
                              style: TextStyle(
                                color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                                fontSize: 14,
                              ),
                              decoration: InputDecoration(
                                labelText: tr('Nama / NISN / NIP', 'Name / Student ID / Staff ID'),
                                hintText: tr('Ketik identitas akun Anda', 'Enter your account ID'),
                                prefixIcon: const Icon(Icons.person_outline_rounded,
                                    color: AppTheme.textSecondary, size: 20),
                              ),
                            ),
                            const SizedBox(height: 14),

                            // Field: Password
                            TextField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _submitLogin(),
                              style: TextStyle(
                                color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                                fontSize: 14,
                              ),
                              decoration: InputDecoration(
                                labelText: tr('Kata Sandi', 'Password'),
                                hintText: '••••••••',
                                prefixIcon: const Icon(Icons.lock_outline_rounded,
                                    color: AppTheme.textSecondary, size: 20),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    color: AppTheme.textSecondary,
                                    size: 20,
                                  ),
                                  onPressed: () =>
                                      setState(() => _obscurePassword = !_obscurePassword),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),

                            // Primary Action Button
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 52)),
                              onPressed: _controller.isLoading ? null : _submitLogin,
                              child: _controller.isLoading
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        color: Colors.white,
                                        strokeWidth: 2.2,
                                      ),
                                    )
                                  : Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Text(tr('Masuk', 'Sign In')),
                                        const SizedBox(width: 8),
                                        const Icon(Icons.arrow_forward_rounded, size: 18),
                                      ],
                                    ),
                            ),
                            const SizedBox(height: 16),

                            // Secondary Clickable Link Below Button
                            Center(
                              child: InkWell(
                                onTap: _showLoginHelpDialog,
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  child: Wrap(
                                    alignment: WrapAlignment.center,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      const Icon(Icons.info_outline_rounded, size: 14, color: AppTheme.textSecondary),
                                      const SizedBox(width: 6),
                                      Text(
                                        tr('Mengalami kendala? ', 'Having trouble? '),
                                        style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                                      ),
                                      Text(
                                        tr('Buka Panduan Login', 'Open Sign-In Guide'),
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: AppTheme.primaryGlow,
                                          fontWeight: FontWeight.w600,
                                          decoration: TextDecoration.underline,
                                          decorationColor: AppTheme.primaryGlow,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Official Tagline
                      Text(
                        tr(
                          'Menjaga Integritas, Mengawal Kejujuran Ujian',
                          'Guarding Integrity, Upholding Exam Honesty',
                        ),
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? AppTheme.textMuted : AppTheme.textMutedLight,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  },
);
  }
}
