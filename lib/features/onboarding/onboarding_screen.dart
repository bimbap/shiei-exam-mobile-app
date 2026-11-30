import 'dart:io';
import 'package:flutter/material.dart';
import '../../config/routes.dart';
import '../../core/auth/token_storage.dart';
import '../../core/i18n/locale_controller.dart';
import '../../core/lockdown/volume_lock_service.dart';
import '../../core/notifications/exam_reminder_service.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/update/app_update_service.dart';
import '../../shared/theme/app_theme.dart';
import '../exam_player/url_exam_player.dart';
import '../settings/widgets/browser_account_picker_sheet.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> with WidgetsBindingObserver {
  final PageController _pageController = PageController();
  int _currentIndex = 0;

  bool _isNotificationGranted = false;
  bool _canInstallPackages = false;
  bool _hasContactsPermission = false;
  bool _contactsPermissionDeniedOnce = false;
  bool _keepBrowserLogin = false;
  bool _browserLoginConnected = false;
  String? _browserLoginEmail;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermissions();
    _loadBrowserModeState(forceGuestIfUnconnected: true);
  }

  Future<void> _loadBrowserModeState({
    bool forceGuestIfUnconnected = false,
  }) async {
    final keep = await TokenStorage.isKeepBrowserLoginEnabled();
    final meta = await TokenStorage.getBrowserLoginMeta();
    final connected = meta['connected'] == true;
    final effectiveKeep = forceGuestIfUnconnected ? (keep && connected) : keep;
    if (forceGuestIfUnconnected && !effectiveKeep && keep) {
      await TokenStorage.setKeepBrowserLoginEnabled(false);
    }
    if (!mounted) return;
    setState(() {
      _keepBrowserLogin = effectiveKeep;
      _browserLoginConnected = connected;
      _browserLoginEmail = meta['email']?.toString();
    });
  }

  Future<void> _setBrowserMode(bool keepLogin) async {
    setState(() => _keepBrowserLogin = keepLogin);
    await TokenStorage.setKeepBrowserLoginEnabled(keepLogin);
    if (!keepLogin) {
      await UrlExamPlayer.clearBrowserSessionCookies();
      await TokenStorage.clearBrowserLoginMeta();
      if (mounted) {
        setState(() {
          _browserLoginConnected = false;
          _browserLoginEmail = null;
        });
      }
    }
  }

  Future<void> _requestAccountsPermission() async {
    final granted = await VolumeLockService.requestGoogleAccountsPermission();
    if (!mounted) return;
    setState(() {
      _hasContactsPermission = granted;
      if (!granted) {
        _contactsPermissionDeniedOnce = true;
      }
    });
  }

  Future<void> _connectGoogleDuringOnboarding() async {
    if (Platform.isAndroid && !_hasContactsPermission) {
      final granted = await VolumeLockService.requestGoogleAccountsPermission();
      if (!mounted) return;
      setState(() => _hasContactsPermission = granted);
    }

    final previousEmail = _browserLoginEmail;
    String? targetUrl;
    String? pickedEmail = await BrowserAccountPickerSheet.pick(
      context,
      currentEmail: _browserLoginEmail,
    );
    await _loadBrowserModeState();
    if (pickedEmail == null || pickedEmail.isEmpty) return;

    if (pickedEmail == BrowserAccountPickerSheet.addAccountSentinel) {
      targetUrl =
          'https://accounts.google.com/AddSession?continue=https%3A%2F%2Fdocs.google.com%2Fforms';
      pickedEmail = null;
    }
    if (!mounted) return;
    await Navigator.of(context).pushNamed(
      AppRoutes.browserConnect,
      arguments: <String, dynamic>{
        if (targetUrl != null) 'initialUrl': targetUrl,
        if (pickedEmail != null) 'prefillEmail': pickedEmail,
        if (previousEmail != null && previousEmail.isNotEmpty)
          'previousEmail': previousEmail,
        'providerLabel': tr('Akun Google', 'Google Account'),
      },
    );
    await _loadBrowserModeState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissions();
    }
  }

  Future<void> _checkPermissions() async {
    final notifGranted = await ExamReminderService.isPermissionGranted();
    final installGranted = await AppUpdateService.instance.canRequestPackageInstalls();
    final contactsGranted = Platform.isAndroid
        ? await VolumeLockService.hasGoogleAccountsPermission()
        : true;
    if (mounted) {
      setState(() {
        _isNotificationGranted = notifGranted;
        _canInstallPackages = installGranted;
        _hasContactsPermission = contactsGranted;
      });
    }
  }

  bool get _canProceed {
    if (_currentIndex == 3) {
      return _isNotificationGranted;
    }
    if (_currentIndex == 4) {
      return _canInstallPackages;
    }
    if (_currentIndex == 5) {
      return _hasContactsPermission;
    }
    return true;
  }

  Future<void> _requestNotification() async {
    await ExamReminderService.requestPermission();
    // Fast polling (up to 5s) to detect permission grant immediately when dialog resolves
    for (int i = 0; i < 10; i++) {
      await Future.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
      final granted = await ExamReminderService.isPermissionGranted();
      if (granted) {
        setState(() {
          _isNotificationGranted = true;
        });
        break;
      }
    }
    await _checkPermissions();
  }

  Future<void> _requestInstallPermission() async {
    await AppUpdateService.instance.openInstallPermissionSettings();
    // Poll to detect when user toggles permission in settings and returns
    for (int i = 0; i < 20; i++) {
      await Future.delayed(const Duration(milliseconds: 1000));
      if (!mounted) return;
      final canInstall = await AppUpdateService.instance.canRequestPackageInstalls();
      if (canInstall) {
        setState(() {
          _canInstallPackages = true;
        });
        break;
      }
    }
    await _checkPermissions();
  }

  void _onNext() async {
    if (!_canProceed) return;
    if (_currentIndex < 7) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic,
      );
    } else {
      await _finishOnboarding();
    }
  }

  Future<void> _finishOnboarding() async {
    await TokenStorage.setOnboardingCompleted(true);
    if (mounted) {
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      } else {
        Navigator.of(context).pushReplacementNamed(AppRoutes.login);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isLast = _currentIndex == 7;
    final isDark = AppTheme.isDark(context);
    final bg = AppTheme.background(context);
    final skipColor = isDark ? AppTheme.textSecondary : const Color(0xFF64748B);
    final dotInactive = isDark ? AppTheme.borderSubtle : const Color(0xFFCBD5E1);
    final bool canSkip = !isLast &&
        _isNotificationGranted &&
        _canInstallPackages &&
        _hasContactsPermission;

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            // Top Bar: Back button on left, Skip button on right (only if all mandatory permissions are granted)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (_currentIndex > 0)
                    IconButton(
                      icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
                      color: skipColor,
                      tooltip: tr('Kembali', 'Back'),
                      onPressed: () {
                        _pageController.previousPage(
                          duration: const Duration(milliseconds: 350),
                          curve: Curves.easeOutCubic,
                        );
                      },
                    )
                  else
                    const SizedBox(width: 40),
                  Opacity(
                    opacity: canSkip ? 1.0 : 0.0,
                    child: IgnorePointer(
                      ignoring: !canSkip,
                      child: TextButton(
                        onPressed: _finishOnboarding,
                        style: TextButton.styleFrom(
                          foregroundColor: skipColor,
                          textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                        child: Text(tr('Lewati', 'Skip')),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Middle: Swipeable Carousel Content (8 Slides)
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: _canProceed ? const BouncingScrollPhysics() : const NeverScrollableScrollPhysics(),
                onPageChanged: (idx) {
                  setState(() => _currentIndex = idx);
                  _checkPermissions();
                },
                children: [
                  _buildSlideLanguageSelector(isDark),
                  _buildSlide1Welcome(isDark),
                  _buildSlideThemeSelector(isDark),
                  _buildSlide2Notification(isDark),
                  _buildSlide3AppInstall(isDark),
                  _buildSlide4ContactsPermission(isDark),
                  _buildSlideBrowserModeSelector(isDark),
                  _buildSlide4Rules(isDark),
                ],
              ),
            ),

            // Bottom Navigation & Dynamic Action Buttons
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
              child: Column(
                children: [
                  // Animated Dots Indicator (8 dots)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(
                      8,
                      (idx) => AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        height: 7,
                        width: _currentIndex == idx ? 28 : 7,
                        decoration: BoxDecoration(
                          color: _currentIndex == idx ? AppTheme.primaryShiei : dotInactive,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Primary Next / Finish Button (Disabled if mandatory permission is not active)
                  ElevatedButton(
                    onPressed: _canProceed ? _onNext : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryShiei,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
                      disabledForegroundColor: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
                      minimumSize: const Size(double.infinity, 52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: _canProceed
                            ? BorderSide.none
                            : BorderSide(
                                color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                                width: 1.0,
                              ),
                      ),
                      elevation: _canProceed ? 4 : 0,
                      shadowColor: _canProceed ? AppTheme.primaryShiei.withValues(alpha: 0.4) : Colors.transparent,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            isLast
                                ? tr('Saya Setuju & Siap Ujian', 'I Agree & Ready for Exam')
                                : (!_canProceed
                                    ? tr('Aktifkan Izin untuk Lanjut', 'Enable Permission to Continue')
                                    : tr('Lanjutkan', 'Continue')),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.3,
                              color: _canProceed
                                  ? Colors.white
                                  : (isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          !_canProceed
                              ? Icons.lock_outline_rounded
                              : (isLast ? Icons.check_circle_rounded : Icons.arrow_forward_rounded),
                          size: 19,
                          color: _canProceed
                              ? Colors.white
                              : (isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- SLIDE 1: LANGUAGE SELECTION (ID / EN) ---
  Widget _buildSlideLanguageSelector(bool isDark) {
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final descColor = isDark ? AppTheme.textSecondary : const Color(0xFF475569);
    final tagBg = isDark ? AppTheme.surfaceCard : const Color(0xFFF1F5F9);
    final tagBorder = isDark ? AppTheme.borderSubtle : const Color(0xFFE2E8F0);
    final circleGradColors = isDark
        ? [AppTheme.primaryGlow.withValues(alpha: 0.22), AppTheme.surfaceDark.withValues(alpha: 0.9)]
        : [AppTheme.primaryGlow.withValues(alpha: 0.18), Colors.white];

    final langCode = LocaleController.instance.languageCode;

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Mascot / Language Avatar Frame
                Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: circleGradColors),
                    border: Border.all(
                      color: AppTheme.primaryShiei.withValues(alpha: 0.35),
                      width: 2.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: isDark ? AppTheme.primaryShiei.withValues(alpha: 0.25) : const Color(0x180F172A),
                        blurRadius: 28,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: ClipOval(
                    child: Image.asset(
                      'assets/images/shiei_mascot_language.webp',
                      fit: BoxFit.cover,
                      cacheWidth: 360,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.translate_rounded,
                        size: 50,
                        color: AppTheme.primaryGlow,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // Tag
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: tagBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: tagBorder),
                  ),
                  child: Text(
                    tr('PILIHAN BAHASA', 'LANGUAGE PREFERENCE'),
                    style: const TextStyle(
                      color: AppTheme.primaryGlow,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // Title
                Text(
                  tr('Pilih Bahasa Aplikasi', 'Choose App Language'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: titleColor,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 8),

                // Description
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: Text(
                    tr(
                      'Pilih bahasa yang paling nyaman untukmu. Kamu bisa mengubahnya kapan saja di Pengaturan.',
                      'Choose the language you are most comfortable with. You can change it anytime in Settings.',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: descColor,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // 2 Language Option Cards
                _buildLanguageCard(
                  title: 'Bahasa Indonesia',
                  subtitle: 'Antarmuka Bahasa Indonesia (Default)',
                  icon: Icons.translate_rounded,
                  iconColor: AppTheme.primaryGlow,
                  code: 'id',
                  isSelected: langCode == 'id',
                  isDark: isDark,
                ),
                const SizedBox(height: 10),
                _buildLanguageCard(
                  title: 'English',
                  subtitle: 'International English Interface',
                  icon: Icons.language_rounded,
                  iconColor: const Color(0xFF38BDF8),
                  code: 'en',
                  isSelected: langCode == 'en',
                  isDark: isDark,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildLanguageCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required String code,
    required bool isSelected,
    required bool isDark,
  }) {
    final activeBg = isDark
        ? AppTheme.primaryShiei.withValues(alpha: 0.18)
        : AppTheme.primaryShiei.withValues(alpha: 0.08);
    final idleBg = isDark ? const Color(0xFF1E293B).withValues(alpha: 0.7) : const Color(0xFFF8FAFC);
    const activeBorder = AppTheme.primaryShiei;
    final idleBorder = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return InkWell(
      onTap: () {
        LocaleController.instance.setLanguage(code);
        setState(() {});
      },
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        constraints: const BoxConstraints(minHeight: 68),
        decoration: BoxDecoration(
          color: isSelected ? activeBg : idleBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? activeBorder : idleBorder,
            width: 1.5,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: AppTheme.primaryShiei.withValues(alpha: isDark ? 0.25 : 0.12),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: isSelected ? 0.2 : 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: TextStyle(
                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                            fontSize: 14.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (isSelected) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryShiei,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            tr('AKTIF', 'ACTIVE'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B),
                      fontSize: 12,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              isSelected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              color: isSelected
                  ? AppTheme.primaryShiei
                  : (isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1)),
              size: 22,
            ),
          ],
        ),
      ),
    );
  }

  // --- SLIDE 2: WELCOME ---
  Widget _buildSlide1Welcome(bool isDark) {
    return _buildSlideContainer(
      isDark: isDark,
      tag: tr('SELAMAT DATANG', 'WELCOME'),
      title: tr('Selamat Datang di Shiei Exam', 'Welcome to Shiei Exam'),
      description: tr(
        'Halo! Saya pengawas digitalmu. Saya akan mendampingi dan memastikan seluruh ujianmu berlangsung aman, tertib, dan lancar.',
        'Hello! I am your digital proctor. I will accompany you and ensure all your exams run safely, orderly, and smoothly.',
      ),
      imageAsset: 'assets/images/shiei_proctor_female_half.webp',
    );
  }

  // --- SLIDE 2: THEME SELECTION (standalone, no _buildSlideContainer) ---

  // --- SLIDE 2: THEME SELECTION ---
  Widget _buildSlideThemeSelector(bool isDark) {
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final descColor = isDark ? AppTheme.textSecondary : const Color(0xFF475569);
    final tagBg = isDark ? AppTheme.surfaceCard : const Color(0xFFF1F5F9);
    final tagBorder = isDark ? AppTheme.borderSubtle : const Color(0xFFE2E8F0);
    final circleGradColors = isDark
        ? [AppTheme.primaryGlow.withValues(alpha: 0.22), AppTheme.surfaceDark.withValues(alpha: 0.9)]
        : [AppTheme.primaryGlow.withValues(alpha: 0.18), Colors.white];

    final currentMode = ThemeController.instance.themeMode;

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
          // Mascot / Theme Avatar Frame
          Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: circleGradColors),
              border: Border.all(
                color: AppTheme.primaryShiei.withValues(alpha: 0.35),
                width: 2.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: isDark ? AppTheme.primaryShiei.withValues(alpha: 0.25) : const Color(0x180F172A),
                  blurRadius: 28,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: ClipOval(
              child: Image.asset(
                'assets/images/shiei_mascot_theme.webp',
                fit: BoxFit.cover,
                cacheWidth: 360,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.palette_rounded,
                  size: 50,
                  color: AppTheme.primaryGlow,
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),

          // Tag
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: tagBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: tagBorder),
            ),
            child: Text(
              tr('PILIHAN TEMA', 'THEME PREFERENCE'),
              style: const TextStyle(
                color: AppTheme.primaryGlow,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.5,
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Title
          Text(
            tr('Pilih Mode Tema', 'Choose Theme Mode'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: titleColor,
              fontSize: 21,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 8),

          // Description
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Text(
              tr(
                'Sesuaikan kenyamanan visual tampilan saat membaca naskah soal dan mengikuti ujian.',
                'Customize visual comfort when reading exam questions and taking tests.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: descColor,
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(height: 18),

          // 3 Theme Option Cards
          _buildThemeCard(
            title: tr('Mode Terang', 'Light Mode'),
            subtitle: tr(
              'Tampilan bersih dan kontras jelas di ruangan terang',
              'Clean display and crisp contrast in bright rooms',
            ),
            icon: Icons.light_mode_rounded,
            iconColor: const Color(0xFFF59E0B),
            mode: ThemeMode.light,
            isSelected: currentMode == ThemeMode.light,
            isDark: isDark,
          ),
          const SizedBox(height: 10),
          _buildThemeCard(
            title: tr('Mode Gelap', 'Dark Mode'),
            subtitle: tr(
              'Mata lebih rileks dan hemat konsumsi baterai',
              'Easier on the eyes and saves battery power',
            ),
            icon: Icons.dark_mode_rounded,
            iconColor: const Color(0xFF818CF8),
            mode: ThemeMode.dark,
            isSelected: currentMode == ThemeMode.dark,
            isDark: isDark,
          ),
          const SizedBox(height: 10),
          _buildThemeCard(
            title: tr('Ikuti Sistem HP', 'Follow Device System'),
            subtitle: tr(
              'Otomatis mengikuti preferensi tema perangkat',
              'Automatically matches your device theme preference',
            ),
            icon: Icons.settings_brightness_rounded,
            iconColor: const Color(0xFF10B981),
            mode: ThemeMode.system,
            isSelected: currentMode == ThemeMode.system,
            isDark: isDark,
          ),
        ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildThemeCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required ThemeMode mode,
    required bool isSelected,
    required bool isDark,
  }) {
    final activeBg = isDark
        ? AppTheme.primaryShiei.withValues(alpha: 0.18)
        : AppTheme.primaryShiei.withValues(alpha: 0.08);
    final idleBg = isDark ? const Color(0xFF1E293B).withValues(alpha: 0.7) : const Color(0xFFF8FAFC);
    const activeBorder = AppTheme.primaryShiei;
    final idleBorder = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return InkWell(
      onTap: () {
        ThemeController.instance.setThemeMode(mode);
        setState(() {});
      },
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        constraints: const BoxConstraints(minHeight: 68),
        decoration: BoxDecoration(
          color: isSelected ? activeBg : idleBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? activeBorder : idleBorder,
            width: 1.5,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: AppTheme.primaryShiei.withValues(alpha: isDark ? 0.25 : 0.12),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: isSelected ? 0.2 : 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: TextStyle(
                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                            fontSize: 14.5,
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isSelected) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryShiei,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            tr('Aktif', 'Active'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B),
                      fontSize: 11.5,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected ? AppTheme.primaryShiei : Colors.transparent,
                border: Border.all(
                  color: isSelected
                      ? AppTheme.primaryShiei
                      : (isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
                  width: 2,
                ),
              ),
              child: isSelected
                  ? const Icon(Icons.check, size: 14, color: Colors.white)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  // --- SLIDE 3: NOTIFICATION PERMISSION ---
  Widget _buildSlide2Notification(bool isDark) {
    return _buildSlideContainer(
      isDark: isDark,
      tag: tr('IZIN PENTING', 'ESSENTIAL PERMISSION'),
      title: tr('Aktifkan Izin Notifikasi', 'Enable Notification Permission'),
      description: tr(
        'Dapatkan ralat soal seketika dari pengawas saat ujian berlangsung, serta pengingat jadwal ujian H-1 dan 30 menit sebelum mulai.',
        'Receive instant question updates from proctors during exams, plus exam schedule reminders 1 day and 30 minutes before start.',
      ),
      imageAsset: 'assets/images/shiei_mascot_notif_female.webp',
      extraContent: Container(
        margin: const EdgeInsets.only(top: 18),
        child: _isNotificationGranted
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: AppTheme.accentGreen.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.accentGreen.withValues(alpha: 0.35)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.check_circle_rounded, color: AppTheme.accentGreen, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      tr('Izin Notifikasi Sudah Aktif', 'Notification Permission Active'),
                      style: const TextStyle(
                        color: AppTheme.accentGreen,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              )
            : OutlinedButton.icon(
                onPressed: _requestNotification,
                style: OutlinedButton.styleFrom(
                  backgroundColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                  foregroundColor: AppTheme.primaryGlow,
                  side: const BorderSide(color: AppTheme.primaryShiei, width: 1.5),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                ),
                icon: const Icon(Icons.notifications_active_rounded, size: 18),
                label: Text(
                  tr('Izinkan Notifikasi Sekarang', 'Allow Notifications Now'),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
      ),
    );
  }

  // --- SLIDE 4: APP INSTALL / UPDATE PERMISSION ---
  Widget _buildSlide3AppInstall(bool isDark) {
    return _buildSlideContainer(
      isDark: isDark,
      tag: tr('PEMBARUAN SISTEM', 'SYSTEM UPDATES'),
      title: tr('Izinkan Pembaruan Otomatis', 'Allow Automatic Updates'),
      description: tr(
        'Agar Shiei Exam selalu mendapatkan pembaruan sistem dan keamanan terbaru dari sekolah secara instan tanpa perlu download manual dari browser.',
        'So Shiei Exam always receives the latest system and security updates from your school instantly without manual browser downloads.',
      ),
      imageAsset: 'assets/images/shiei_mascot_student_female.webp',
      extraContent: Container(
        margin: const EdgeInsets.only(top: 18),
        child: _canInstallPackages
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: AppTheme.accentGreen.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.accentGreen.withValues(alpha: 0.35)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.verified_rounded, color: AppTheme.accentGreen, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      tr('Izin Pembaruan Sudah Aktif', 'Update Permission Active'),
                      style: const TextStyle(
                        color: AppTheme.accentGreen,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              )
            : OutlinedButton.icon(
                onPressed: _requestInstallPermission,
                style: OutlinedButton.styleFrom(
                  backgroundColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                  foregroundColor: AppTheme.primaryGlow,
                  side: const BorderSide(color: AppTheme.primaryShiei, width: 1.5),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                ),
                icon: const Icon(Icons.system_update_rounded, size: 18),
                label: Text(
                  tr('Buka Setelan Izin Instalasi', 'Open Install Permission Settings'),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
      ),
    );
  }

  // --- SLIDE 5: CONTACTS / GOOGLE ACCOUNT LIST PERMISSION ---
  Widget _buildSlide4ContactsPermission(bool isDark) {
    return _buildSlideContainer(
      isDark: isDark,
      tag: tr('IZIN AKUN & KONTAK', 'ACCOUNT & CONTACTS PERMISSION'),
      title: tr('Akses Daftar Akun Perangkat', 'Device Account List Access'),
      description: tr(
        'Wajib diaktifkan sebelum memilih mode peramban ujian agar SHIEI dapat membaca daftar akun Google perangkat dengan aman di dalam aplikasi tanpa dialog bawaan OS.',
        'Required before choosing the exam browser mode so SHIEI can safely read your device Google account list in-app without OS system popups.',
      ),
      imageAsset: 'assets/images/shiei_mascot_contacts.webp',
      extraContent: Container(
        margin: const EdgeInsets.only(top: 18),
        child: _hasContactsPermission
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: AppTheme.accentGreen.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppTheme.accentGreen.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      color: AppTheme.accentGreen,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      tr('Izin Akses Akun Sudah Aktif', 'Account Access Permission Active'),
                      style: const TextStyle(
                        color: AppTheme.accentGreen,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              )
            : Column(
                children: [
                  OutlinedButton.icon(
                    onPressed: _requestAccountsPermission,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: isDark
                          ? const Color(0xFF1E293B)
                          : const Color(0xFFF1F5F9),
                      foregroundColor: AppTheme.primaryGlow,
                      side: const BorderSide(
                        color: AppTheme.primaryShiei,
                        width: 1.5,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                    ),
                    icon: const Icon(Icons.contacts_rounded, size: 18),
                    label: Text(
                      tr('Izinkan Akses Akun & Kontak', 'Allow Account & Contacts Access'),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  if (_contactsPermissionDeniedOnce) ...[
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: VolumeLockService.openAppPermissionSettings,
                      icon: const Icon(Icons.settings_outlined, size: 15),
                      label: Text(
                        tr('Buka Setelan Izin Aplikasi', 'Open App Permission Settings'),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }

  // --- SLIDE 6: BROWSER SESSION MODE (CONNECTED VS GUEST INCOGNITO) ---
  Widget _buildSlideBrowserModeSelector(bool isDark) {
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final descColor = isDark ? AppTheme.textSecondary : const Color(0xFF475569);
    final tagBg = isDark ? AppTheme.surfaceCard : const Color(0xFFF1F5F9);
    final tagBorder = isDark ? AppTheme.borderSubtle : const Color(0xFFE2E8F0);

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 112,
                  height: 112,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: isDark
                          ? [
                              AppTheme.primaryGlow.withValues(alpha: 0.24),
                              AppTheme.surfaceDark.withValues(alpha: 0.9),
                            ]
                          : [
                              AppTheme.primaryGlow.withValues(alpha: 0.16),
                              Colors.white,
                            ],
                    ),
                    border: Border.all(
                      color: AppTheme.primaryShiei.withValues(alpha: 0.35),
                      width: 2.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: isDark
                            ? AppTheme.primaryShiei.withValues(alpha: 0.25)
                            : const Color(0x180F172A),
                        blurRadius: 24,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: ClipOval(
                    child: Image.asset(
                      'assets/images/shiei_mascot_browser_glasses.webp',
                      fit: BoxFit.cover,
                      cacheWidth: 360,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.public_rounded,
                        size: 46,
                        color: AppTheme.primaryGlow,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: tagBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: tagBorder),
                  ),
                  child: Text(
                    tr('PREFERENSI BROWSER UJIAN', 'EXAM BROWSER PREFERENCE'),
                    style: const TextStyle(
                      color: AppTheme.primaryGlow,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  tr('Mode Login Browser Ujian', 'Exam Browser Login Mode'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: titleColor,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: Text(
                    tr(
                      'Tentukan apakah browser ujian menyimpan sesi akun Anda atau selalu berjalan bersih tanpa history (Incognito). Dapat diubah kapan saja di Pengaturan.',
                      'Choose whether the exam browser saves your account session or always runs cleanly without history (Incognito). Can be changed anytime in Settings.',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: descColor,
                      fontSize: 12.5,
                      height: 1.45,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                _buildBrowserModeCard(
                  title: tr('Mode Guest (Incognito)', 'Guest Mode (Incognito)'),
                  subtitle: tr('Mode penyamaran penuh', 'Full incognito browsing mode'),
                  icon: Icons.security_rounded,
                  iconColor: const Color(0xFF10B981),
                  isSelected: !_keepBrowserLogin,
                  isDark: isDark,
                  onTap: () => _setBrowserMode(false),
                ),
                const SizedBox(height: 10),
                _buildBrowserModeCard(
                  title: 'Connected Account',
                  subtitle: _browserLoginConnected
                      ? tr(
                          'Terhubung: ${_browserLoginEmail ?? 'Akun Aktif'}',
                          'Connected: ${_browserLoginEmail ?? 'Active Account'}',
                        )
                      : tr(
                          'Simpan login Google / portal CBT agar siap dipakai saat ujian',
                          'Save Google / CBT portal login so it is ready during exams',
                        ),
                  icon: Icons.verified_user_rounded,
                  iconColor: AppTheme.primaryGlow,
                  isSelected: _keepBrowserLogin,
                  isDark: isDark,
                  onTap: () => _setBrowserMode(true),
                  trailingAction: _keepBrowserLogin
                      ? TextButton.icon(
                          onPressed: _connectGoogleDuringOnboarding,
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                          ),
                          icon: const Icon(Icons.login_rounded, size: 15),
                          label: Text(
                            _browserLoginConnected
                                ? tr('Ganti Akun', 'Switch Account')
                                : tr('Hubungkan Sekarang', 'Connect Now'),
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBrowserModeCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required bool isSelected,
    required bool isDark,
    required VoidCallback onTap,
    Widget? trailingAction,
  }) {
    final activeBg = isDark
        ? AppTheme.primaryShiei.withValues(alpha: 0.18)
        : AppTheme.primaryShiei.withValues(alpha: 0.08);
    final idleBg = isDark
        ? const Color(0xFF1E293B).withValues(alpha: 0.7)
        : const Color(0xFFF8FAFC);
    final idleBorder = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final subColor = isDark ? AppTheme.textSecondary : const Color(0xFF64748B);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isSelected ? activeBg : idleBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? AppTheme.primaryShiei : idleBorder,
            width: isSelected ? 1.8 : 1.1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: iconColor, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: titleColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 11.5, color: subColor, height: 1.35),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  isSelected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: isSelected ? AppTheme.primaryShiei : subColor,
                  size: 20,
                ),
              ],
            ),
            if (trailingAction != null) ...[
              const SizedBox(height: 6),
              Align(alignment: Alignment.centerRight, child: trailingAction),
            ],
          ],
        ),
      ),
    );
  }

  // --- SLIDE 4: GENERAL EXAM RULES ---
  Widget _buildSlide4Rules(bool isDark) {
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final cardBg = isDark ? const Color(0xFF1E293B).withValues(alpha: 0.65) : const Color(0xFFF8FAFC);
    final cardBorder = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textHead = isDark ? Colors.white : const Color(0xFF0F172A);
    final textDesc = isDark ? AppTheme.textSecondary : const Color(0xFF64748B);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: Column(
        children: [
          // Trio Banner illustration
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isDark ? AppTheme.borderSubtle : const Color(0xFFE2E8F0),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.06),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(17),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Image.asset(
                  'assets/images/shiei_quad_banner.webp',
                  fit: BoxFit.cover,
                  cacheWidth: 800,
                ),
              ),
            ),
          ),

          // Tag
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: isDark ? AppTheme.surfaceCard : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: isDark ? AppTheme.borderSubtle : const Color(0xFFE2E8F0)),
            ),
            child: Text(
              tr('TATA TERTIB UJIAN', 'EXAM REGULATIONS'),
              style: const TextStyle(
                color: AppTheme.primaryGlow,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.5,
              ),
            ),
          ),
          const SizedBox(height: 12),

          Text(
            tr('Tata Tertib & Etika Ujian', 'Exam Rules & Ethics'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: titleColor,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            tr(
              'Harap patuhi ketentuan berikut demi ketertiban dan kejujuran ujian:',
              'Please follow these rules to ensure an orderly and honest exam:',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: textDesc,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 18),

          // Rule 1: Ketenangan
          _buildRuleItem(
            icon: Icons.volume_off_rounded,
            iconColor: const Color(0xFF38BDF8),
            title: tr('Jaga Ketenangan Ruangan', 'Keep the Room Quiet'),
            desc: tr(
              'Dilarang membuat kegaduhan, berbicara, atau mengganggu konsentrasi peserta ujian lain.',
              'Do not make noise, talk, or disturb other exam participants.',
            ),
            cardBg: cardBg,
            cardBorder: cardBorder,
            textHead: textHead,
            textDesc: textDesc,
          ),
          const SizedBox(height: 10),

          // Rule 2: Kejujuran & Mandiri
          _buildRuleItem(
            icon: Icons.edit_note_rounded,
            iconColor: const Color(0xFFF59E0B),
            title: tr('Jujur & Mengerjakan Mandiri', 'Be Honest & Work Independently'),
            desc: tr(
              'Dilarang mencontek, bekerja sama, membawa catatan, atau membuka aplikasi lain di luar ujian.',
              'Do not cheat, collaborate, bring notes, or open other apps outside the exam.',
            ),
            cardBg: cardBg,
            cardBorder: cardBorder,
            textHead: textHead,
            textDesc: textDesc,
          ),
          const SizedBox(height: 10),

          // Rule 3: Disiplin & Patuh Pengawas
          _buildRuleItem(
            icon: Icons.school_rounded,
            iconColor: AppTheme.accentGreen,
            title: tr('Patuhi Arahan Pengawas', 'Follow Proctor Instructions'),
            desc: tr(
              'Disiplin mengikuti seluruh instruksi, waktu pengerjaan, dan ketentuan dari guru pengawas.',
              'Follow all instructions, exam timing, and rules from the supervising proctor.',
            ),
            cardBg: cardBg,
            cardBorder: cardBorder,
            textHead: textHead,
            textDesc: textDesc,
          ),
        ],
      ),
    );
  }

  Widget _buildRuleItem({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String desc,
    required Color cardBg,
    required Color cardBorder,
    required Color textHead,
    required Color textDesc,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cardBorder, width: 1.2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: iconColor, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: textHead,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  desc,
                  style: TextStyle(
                    color: textDesc,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- GENERIC SLIDE LAYOUT (vertically centered) ---
  Widget _buildSlideContainer({
    required bool isDark,
    required String tag,
    required String title,
    required String description,
    required String imageAsset,
    Widget? extraContent,
  }) {
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final descColor = isDark ? AppTheme.textSecondary : const Color(0xFF475569);
    final tagBg = isDark ? AppTheme.surfaceCard : const Color(0xFFF1F5F9);
    final tagBorder = isDark ? AppTheme.borderSubtle : const Color(0xFFE2E8F0);
    final circleGradColors = isDark
        ? [AppTheme.primaryGlow.withValues(alpha: 0.22), AppTheme.surfaceDark.withValues(alpha: 0.9)]
        : [AppTheme.primaryGlow.withValues(alpha: 0.18), Colors.white];

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Avatar Frame
                Container(
                  width: 220,
                  height: 220,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: circleGradColors),
                    border: Border.all(
                      color: AppTheme.primaryShiei.withValues(alpha: 0.35),
                      width: 2.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: isDark ? AppTheme.primaryShiei.withValues(alpha: 0.25) : const Color(0x180F172A),
                        blurRadius: 36,
                        spreadRadius: 3,
                      ),
                    ],
                  ),
                  child: ClipOval(
                    child: Image.asset(
                      imageAsset,
                      fit: BoxFit.cover,
                      cacheWidth: 660,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.person_rounded,
                        size: 70,
                        color: AppTheme.primaryGlow,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                // Eyebrow Tag
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: tagBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: tagBorder),
                  ),
                  child: Text(
                    tag,
                    style: const TextStyle(
                      color: AppTheme.primaryGlow,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Title
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: titleColor,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 10),

                // Description
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: Text(
                    description,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: descColor,
                      fontSize: 13,
                      height: 1.48,
                    ),
                  ),
                ),

                if (extraContent != null) extraContent,
              ],
            ),
          ),
        );
      },
    );
  }
}
