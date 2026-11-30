import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../config/routes.dart';
import '../../core/api/api_client.dart';
import '../../core/api/endpoints.dart';
import '../../core/auth/token_storage.dart';
import '../../core/i18n/locale_controller.dart';
import '../../core/lockdown/alarm_player_service.dart';
import '../../core/lockdown/lockdown_service.dart';
import '../../core/lockdown/volume_lock_service.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/widgets/app_notification.dart';

class LockedScreen extends StatefulWidget {
  final Map<String, dynamic>? arguments;

  const LockedScreen({super.key, this.arguments});

  @override
  State<LockedScreen> createState() => _LockedScreenState();
}

class _LockedScreenState extends State<LockedScreen> with WidgetsBindingObserver {
  final ApiClient _api = ApiClient();
  bool _isChecking = false;
  bool _isAlarmMuted = false;
  bool _isAntiAlarmBypassed = false;
  int? _examId;
  Timer? _autoPollTimer;
  Map<String, dynamic>? _currentUser;
  String? _qrPayload;
  bool _isQrExpanded = false;

  void _toggleQr() {
    HapticFeedback.lightImpact();
    setState(() {
      _isQrExpanded = !_isQrExpanded;
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final rawId = widget.arguments?['exam_id'];
    _examId = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
    _loadStudentData();

    // Restore normal system bars and status overlay upon ejection
    VolumeLockService.setKioskSystemBarsBlocked(false);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: SystemUiOverlay.values);
    AppTheme.applySystemOverlayStyle();
    
    // Check if debug anti-alarm bypass is active
    if (kDebugMode) {
      TokenStorage.isAntiAlarmBypassEnabled().then((bypassed) {
        if (bypassed && mounted) {
          setState(() {
            _isAlarmMuted = true;
            _isAntiAlarmBypassed = true;
          });
        }
      });
    }

    // Ensure the loud security siren continues blasting continuously (unless bypassed in debug)
    // lockHardwareVolume: false allows the student to lower volume with physical volume buttons
    AlarmPlayerService.playSiren(lockHardwareVolume: false);

    // Auto-poll unlock status every 4 seconds — only for anti-cheat lockouts, NOT for proctor_kick (terminated)
    final eventType = widget.arguments?['event_type'] ?? '';
    final bool isProctorKick = eventType == 'proctor_kick';
    if (_examId != null && !isProctorKick) {
      _autoPollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
        if (!_isChecking && mounted) {
          _silentCheckUnlock();
        }
      });
    }
  }

  Future<void> _loadStudentData() async {
    try {
      final user = await TokenStorage.getUser();
      if (user != null && mounted) {
        setState(() {
          _currentUser = user;
          final studentId = user['id'];
          final studentName = user['name'] ?? tr('Siswa', 'Student');
          final nisn = user['nisn'] ?? user['username'] ?? '-';
          _qrPayload = jsonEncode({
            'app': 'shiei',
            'action': 'unblock',
            'exam_id': _examId ?? 0,
            'student_id': studentId,
            'name': studentName,
            'nisn': nisn,
            'time': DateTime.now().millisecondsSinceEpoch,
          });
        });
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      AlarmPlayerService.stopSiren();
      if (mounted && !_isAlarmMuted) {
        setState(() => _isAlarmMuted = true);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoPollTimer?.cancel();
    AppNotification.hide();
    AlarmPlayerService.stopSiren();
    LockdownService().resetViolationState();
    AppTheme.applySystemOverlayStyle();
    super.dispose();
  }

  /// Silent background polling without blocking the UI
  Future<void> _silentCheckUnlock() async {
    if (_examId == null) return;
    try {
      final devCharging = await VolumeLockService.isDeviceCharging();
      final bat = await VolumeLockService.getBatteryLevel();
      final net = await VolumeLockService.getNetworkType();
      final res = await _api.get(
        ApiEndpoints.progressByExam(_examId!),
        queryParameters: {
          'is_charging': devCharging ? 1 : 0,
          'battery_level': bat,
          'network_type': net,
        },
      );
      final progress = res.data['data'];
      if (progress == null) return;

      final dynamic rawLocked = progress['is_locked'];
      final bool isLocked = rawLocked == true ||
          rawLocked == 1 ||
          rawLocked == '1' ||
          progress['status'] == 'locked' ||
          progress['status'] == 'terminated';
      final bool wasUnlocked = progress['was_unlocked'] == true ||
          progress['unlocked_at'] != null;

      if (!isLocked && wasUnlocked && mounted) {
        _handleUnlockedSuccess();
      }
    } catch (_) {}
  }

  Future<void> _checkUnlockStatus() async {
    if (_examId == null) {
      _returnToExamList();
      return;
    }

    setState(() => _isChecking = true);

    try {
      final devCharging = await VolumeLockService.isDeviceCharging();
      final bat = await VolumeLockService.getBatteryLevel();
      final net = await VolumeLockService.getNetworkType();
      final res = await _api.get(
        ApiEndpoints.progressByExam(_examId!),
        queryParameters: {
          'is_charging': devCharging ? 1 : 0,
          'battery_level': bat,
          'network_type': net,
        },
      );
      setState(() => _isChecking = false);

      final progress = res.data['data'];
      final dynamic rawLocked = progress != null ? progress['is_locked'] : true;
      final bool isLocked = progress == null ||
          rawLocked == true ||
          rawLocked == 1 ||
          rawLocked == '1' ||
          progress['status'] == 'locked' ||
          progress['status'] == 'terminated';
      final bool wasUnlocked = progress != null &&
          (progress['was_unlocked'] == true || progress['unlocked_at'] != null);

      if (!isLocked && wasUnlocked && mounted) {
        _handleUnlockedSuccess();
      } else if (mounted) {
        AppNotification.showError(
          context,
          tr('Ujian Masih Terkunci', 'Exam Still Locked'),
          subtitle: tr(
            'Silakan temui pengawas di ruang ujian untuk membuka sesi.',
            'Please see the proctor in the exam room to unlock your session.',
          ),
        );
      }
    } catch (_) {
      setState(() => _isChecking = false);
      if (mounted) {
        AppNotification.showError(
          context,
          tr('Pemeriksaan Gagal', 'Check Failed'),
          subtitle: tr(
            'Periksa koneksi ke server ujian.',
            'Check your connection to the exam server.',
          ),
        );
      }
    }
  }

  void _handleUnlockedSuccess() {
    _autoPollTimer?.cancel();
    AlarmPlayerService.stopSiren();
    LockdownService().resetViolationState();
    final isDark = AppTheme.isDark(context);
    final dialogBg = isDark ? AppTheme.surfaceDark : Colors.white;
    final dialogBorder = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final contentColor = isDark ? AppTheme.textSecondary : const Color(0xFF475569);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: dialogBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: dialogBorder),
        ),
        title: Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: AppTheme.accentGreen, size: 24),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tr('Kunci Telah Dibuka!', 'Session Unlocked!'),
                style: TextStyle(color: titleColor, fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          tr(
            'Pengawas telah membuka kunci sesi ujian Anda. Anda sekarang dapat memulai kembali ujian.',
            'The proctor has unlocked your exam session. You can now resume the exam.',
          ),
          style: TextStyle(color: contentColor, fontSize: 13, height: 1.4),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.accentGreen,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _returnToExamList();
            },
            child: Text(tr('Kembali ke Daftar Ujian', 'Back to Exam List')),
          ),
        ],
      ),
    );
  }

  void _returnToExamList() {
    _autoPollTimer?.cancel();
    AlarmPlayerService.stopSiren();
    LockdownService().resetViolationState();
    AppTheme.applySystemOverlayStyle();
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushNamedAndRemoveUntil(AppRoutes.examList, (r) => false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final rawEventType = widget.arguments?['event_type'] ?? 'other';
    final rawDetails = widget.arguments?['details'] ??
        widget.arguments?['lock_reason'] ??
        tr(
          'Aplikasi kehilangan fokus atau terjadi pelanggaran sistem.',
          'The app lost focus or a system violation occurred.',
        );

    String formatViolationTitle(String type) {
      switch (type) {
        case 'screenshot_attempt':
          return tr('Percobaan Tangkapan Layar (Screenshot)', 'Screenshot Attempt Detected');
        case 'app_minimize':
          return tr('Keluar dari Aplikasi Ujian', 'Left Exam Application');
        case 'tab_switch':
        case 'loss_of_focus':
          return tr('Peralihan Aplikasi / Kehilangan Fokus', 'App Switch / Loss of Focus');
        case 'split_screen':
          return tr('Layar Terbelah (Split Screen)', 'Split Screen Detected');
        case 'bluetooth_enabled':
          return tr('Koneksi Bluetooth Aktif', 'Bluetooth Connection Active');
        case 'external_display':
          return tr('Layar Eksternal / Screen Mirroring Tersambung', 'External Display / Screen Mirroring Connected');
        case 'overlay_detected':
          return tr('Aplikasi Overlay / Tirai Notifikasi', 'Overlay App / Notification Shade');
        case 'notification_pulldown':
          return tr('Membuka Notifikasi Sistem', 'System Notification Pulldown');
        case 'volume_tamper':
          return tr('Manipulasi Volume Suara', 'Audio Volume Tampering');
        case 'phone_call_detected':
          return tr('Panggilan Suara / Telepon Aktif', 'Active Voice / Phone Call');
        case 'proctor_kick':
          return tr('Dikeluarkan oleh Pengawas Ujian', 'Removed by Exam Proctor');
        default:
          return tr('Pelanggaran Keamanan Kiosk', 'Kiosk Security Violation');
      }
    }

    String formatViolationDescription(String type, String details) {
      switch (type) {
        case 'proctor_kick':
          return details.isNotEmpty
              ? details
              : tr(
                  'Sesi ujian Anda telah dihentikan secara langsung oleh Pengawas Ujian di ruang monitoring.',
                  'Your exam session has been terminated directly by the Exam Proctor in the monitoring room.',
                );
        case 'phone_call_detected':
          return tr(
            'Sistem mendeteksi adanya panggilan suara atau telepon yang aktif saat ujian berlangsung.',
            'The system detected an active voice or phone call during the exam.',
          );
        case 'screenshot_attempt':
          return tr(
            'Sistem mendeteksi upaya pengambilan tangkapan layar (screenshot/screen recording). Demi integritas ujian, tindakan ini dilarang keras.',
            'The system detected a screenshot or screen recording attempt. For exam integrity, this action is strictly prohibited.',
          );
        case 'app_minimize':
          return tr(
            'Siswa meminimalkan atau keluar dari aplikasi ujian ke menu beranda HP.',
            'The student minimized or exited the exam app to the home screen.',
          );
        case 'tab_switch':
        case 'loss_of_focus':
          return tr(
            'Aplikasi ujian kehilangan fokus utama karena beralih ke aplikasi lain, menekan tombol recent apps, atau membuka jendela lain.',
            'The exam app lost primary focus by switching to another app, pressing recent apps, or opening another window.',
          );
        case 'split_screen':
          return tr(
            'Sistem mendeteksi pembagian layar (split-screen / multi-window) saat ujian berlangsung.',
            'The system detected split-screen or multi-window mode during the exam.',
          );
        case 'bluetooth_enabled':
          return tr(
            'Koneksi Bluetooth terdeteksi aktif saat ujian berjalan.',
            'Bluetooth was detected active during the exam.',
          );
        case 'external_display':
          return tr(
            'Kabel HDMI, adapter display, atau screen mirroring nirkabel terdeteksi tersambung ke perangkat.',
            'An HDMI cable, display adapter, or wireless screen mirroring was detected connected to the device.',
          );
        case 'overlay_detected':
          return tr(
            'Aplikasi overlay atau tirai notifikasi terdeteksi di atas layar ujian. Pastikan tidak ada aplikasi mengambang (floating app, bubble chat, atau translation overlay) yang aktif.',
            'An overlay app or notification shade was detected over the exam screen. Make sure no floating apps, chat bubbles, or translation overlays are active.',
          );
        case 'notification_pulldown':
          return tr(
            'Bilah status atau panel notifikasi ditarik ke bawah saat ujian sedang berlangsung.',
            'The status bar or notification panel was pulled down during the exam.',
          );
        default:
          return details;
      }
    }

    final displayTitle = formatViolationTitle(rawEventType);
    final displayDesc = formatViolationDescription(rawEventType, rawDetails);
    final pageBg = isDark ? const Color(0xFF140A0A) : AppTheme.backgroundLight;

    return PopScope(
      canPop: false, // Prevent physical back navigation while locked
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.systemOverlayStyle,
        child: Scaffold(
          backgroundColor: pageBg,
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Flashing Danger Icon with Concentric Bezel
                      Container(
                        width: 88,
                        height: 88,
                        decoration: BoxDecoration(
                          color: AppTheme.dangerRed.withOpacity(isDark ? 0.15 : 0.10),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppTheme.dangerRed.withOpacity(isDark ? 0.6 : 0.45),
                            width: 3,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppTheme.dangerRed.withOpacity(isDark ? 0.25 : 0.15),
                              blurRadius: 32,
                              spreadRadius: 4,
                            ),
                          ],
                        ),
                        child: Icon(
                          rawEventType == 'proctor_kick' ? Icons.person_off_rounded : Icons.lock_person_rounded,
                          size: 46,
                          color: AppTheme.dangerRed,
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Title
                      Text(
                        rawEventType == 'proctor_kick'
                            ? tr('SESI UJIAN DIHENTIKAN', 'EXAM SESSION TERMINATED')
                            : tr('UJIAN TERKUNCI!', 'EXAM LOCKED!'),
                        style: const TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.dangerRed,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Subtitle
                      Text(
                        rawEventType == 'proctor_kick'
                            ? tr(
                                'Pengawas ujian telah mengeluarkan Anda dari sesi ujian ini. Akses pengerjaan soal dihentikan.',
                                'The exam proctor has removed you from this exam session. Access to the exam sheet has been stopped.',
                              )
                            : tr(
                                'Sistem mendeteksi aktivitas mencurigakan saat ujian berlangsung. Sesi ujian Anda telah dihentikan otomatis.',
                                'The system detected suspicious activity during the exam. Your exam session has been automatically locked.',
                              ),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B),
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Violation Detail Box
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          color: isDark ? AppTheme.surfaceDark : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isDark ? AppTheme.dangerDark.withOpacity(0.7) : const Color(0xFFFECACA),
                          ),
                          boxShadow: isDark
                              ? []
                              : [
                                  BoxShadow(
                                    color: const Color(0xFFEF4444).withOpacity(0.06),
                                    blurRadius: 12,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.warning_amber_rounded,
                                  color: isDark ? AppTheme.accentYellow : const Color(0xFFD97706),
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    displayTitle,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: isDark ? Colors.white : const Color(0xFF991B1B),
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              displayDesc,
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? AppTheme.textSecondary : const Color(0xFF475569),
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Instructions Box
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isDark ? AppTheme.primaryShiei.withOpacity(0.08) : const Color(0xFFFFF7ED),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isDark ? AppTheme.primaryShiei.withOpacity(0.25) : const Color(0xFFFED7AA),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.directions_walk_rounded,
                              color: isDark ? AppTheme.primaryGlow : const Color(0xFFEA580C),
                              size: 22,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                rawEventType == 'proctor_kick'
                                    ? tr(
                                        'Silakan temui Pengawas Ujian di meja pengawas untuk konfirmasi dan arahan lebih lanjut.',
                                        'Please see the Exam Proctor at the proctor desk for confirmation and further instructions.',
                                      )
                                    : tr(
                                        'Silakan bawa HP ini ke Pengawas Ujian untuk membuka status kunci ujian Anda.',
                                        'Please bring this phone to the Exam Proctor to unlock your exam session.',
                                      ),
                                style: TextStyle(
                                  color: isDark ? Colors.white : const Color(0xFF9A3412),
                                  fontSize: 12,
                                  height: 1.35,
                                  fontWeight: isDark ? FontWeight.normal : FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // QR Code Unblock Card — only shown for anti-cheat lockouts, not proctor_kick
                      if (_qrPayload != null && rawEventType != 'proctor_kick') ...[
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeInOutCubic,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: isDark ? AppTheme.surfaceDark : Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: _isQrExpanded
                                  ? const Color(0xFF8B5CF6).withOpacity(isDark ? 0.6 : 0.4)
                                  : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: _isQrExpanded
                                    ? const Color(0xFF8B5CF6).withOpacity(isDark ? 0.15 : 0.08)
                                    : Colors.black.withOpacity(isDark ? 0.25 : 0.05),
                                blurRadius: _isQrExpanded ? 18 : 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Material(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(20),
                            child: InkWell(
                              onTap: _toggleQr,
                              borderRadius: BorderRadius.circular(20),
                              splashColor: const Color(0xFF8B5CF6).withOpacity(0.08),
                              highlightColor: const Color(0xFF8B5CF6).withOpacity(0.04),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 16),
                                child: Column(
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(6),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF8B5CF6).withOpacity(0.12),
                                            shape: BoxShape.circle,
                                          ),
                                          child: const Icon(Icons.qr_code_2_rounded, color: Color(0xFF8B5CF6), size: 19),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          tr('QR Buka Kunci Pengawas', 'Proctor Unlock QR'),
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      tr(
                                        'Tunjukkan QR ini ke Pengawas untuk scan buka kunci instan',
                                        'Show this QR code to the Proctor for instant unlock scan',
                                      ),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B),
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    // Interactive Toggle Pill
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: _isQrExpanded
                                            ? const Color(0xFF8B5CF6).withOpacity(isDark ? 0.20 : 0.10)
                                            : const Color(0xFF8B5CF6).withOpacity(isDark ? 0.12 : 0.06),
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: const Color(0xFF8B5CF6).withOpacity(_isQrExpanded ? 0.45 : 0.25),
                                          width: 1,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            _isQrExpanded ? Icons.visibility_off_rounded : Icons.qr_code_rounded,
                                            size: 14,
                                            color: const Color(0xFF8B5CF6),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            _isQrExpanded
                                                ? tr('Sembunyikan QR', 'Hide QR')
                                                : tr('Tampilkan QR', 'Show QR'),
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF8B5CF6),
                                              letterSpacing: 0.2,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          AnimatedRotation(
                                            turns: _isQrExpanded ? 0.5 : 0.0,
                                            duration: const Duration(milliseconds: 240),
                                            curve: Curves.easeInOutCubic,
                                            child: const Icon(
                                              Icons.keyboard_arrow_down_rounded,
                                              size: 16,
                                              color: Color(0xFF8B5CF6),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    // Expandable QR Container
                                    ClipRect(
                                      child: AnimatedSize(
                                        duration: const Duration(milliseconds: 280),
                                        curve: Curves.easeInOutCubic,
                                        alignment: Alignment.topCenter,
                                        child: _isQrExpanded
                                            ? Column(
                                                children: [
                                                  const SizedBox(height: 14),
                                                  Container(
                                                    padding: const EdgeInsets.all(12),
                                                    decoration: BoxDecoration(
                                                      color: Colors.white,
                                                      borderRadius: BorderRadius.circular(16),
                                                      border: Border.all(color: const Color(0xFFCBD5E1)),
                                                      boxShadow: [
                                                        BoxShadow(
                                                          color: Colors.black.withOpacity(0.04),
                                                          blurRadius: 8,
                                                          offset: const Offset(0, 2),
                                                        ),
                                                      ],
                                                    ),
                                                    child: QrImageView(
                                                      data: _qrPayload!,
                                                      version: QrVersions.auto,
                                                      size: 175.0,
                                                      eyeStyle: const QrEyeStyle(
                                                        eyeShape: QrEyeShape.square,
                                                        color: Color(0xFF0F172A),
                                                      ),
                                                      dataModuleStyle: const QrDataModuleStyle(
                                                        dataModuleShape: QrDataModuleShape.square,
                                                        color: Color(0xFF0F172A),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(height: 12),
                                                  Builder(
                                                    builder: (context) {
                                                      final String studentName = (_currentUser?['name'] ?? tr('Siswa', 'Student')).toString().trim();
                                                      final String rawNisn = (_currentUser?['nisn'] ?? '').toString().trim();
                                                      final bool hasNisn = rawNisn.isNotEmpty && rawNisn != '-';

                                                      return Container(
                                                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                                        decoration: BoxDecoration(
                                                          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                                                          borderRadius: BorderRadius.circular(10),
                                                          border: Border.all(
                                                            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                                          ),
                                                        ),
                                                        child: hasNisn
                                                            ? Column(
                                                                mainAxisSize: MainAxisSize.min,
                                                                children: [
                                                                  Text(
                                                                    studentName,
                                                                    textAlign: TextAlign.center,
                                                                    style: TextStyle(
                                                                      fontSize: 12,
                                                                      fontWeight: FontWeight.bold,
                                                                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                                                                    ),
                                                                  ),
                                                                  const SizedBox(height: 2),
                                                                  Text(
                                                                    rawNisn,
                                                                    textAlign: TextAlign.center,
                                                                    style: TextStyle(
                                                                      fontSize: 10.5,
                                                                      fontWeight: FontWeight.w500,
                                                                      color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B),
                                                                    ),
                                                                  ),
                                                                ],
                                                              )
                                                            : Text(
                                                                studentName,
                                                                textAlign: TextAlign.center,
                                                                style: TextStyle(
                                                                  fontSize: 11.5,
                                                                  fontWeight: FontWeight.w600,
                                                                  color: isDark ? Colors.white70 : const Color(0xFF334155),
                                                                ),
                                                              ),
                                                      );
                                                    },
                                                  ),
                                                ],
                                              )
                                            : const SizedBox.shrink(),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Primary Action: proctor_kick = go home; anti-cheat lockout = check unlock
                      if (rawEventType == 'proctor_kick') ...[  
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF334155),
                            foregroundColor: Colors.white,
                            minimumSize: const Size(double.infinity, 50),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: const Icon(Icons.home_rounded, size: 20),
                          label: Text(tr('Kembali ke Beranda Ujian', 'Back to Exam Home')),
                          onPressed: _returnToExamList,
                        ),
                      ] else ...[  
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primaryShiei,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(double.infinity, 50),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: _isChecking
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                )
                              : const Icon(Icons.refresh_rounded, size: 20),
                          label: Text(tr('Cek Status Buka Kunci dari Pengawas', 'Check Proctor Unlock Status')),
                          onPressed: _isChecking ? null : _checkUnlockStatus,
                        ),
                      ],
                      const SizedBox(height: 12),

                      // Secondary Action: Mute or Restart Alarm Siren
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _isAlarmMuted
                                ? (isDark ? AppTheme.textSecondary : const Color(0xFF475569))
                                : (isDark ? AppTheme.dangerRed : const Color(0xFFDC2626)),
                            backgroundColor: _isAlarmMuted
                                ? (isDark ? Colors.transparent : Colors.white)
                                : (isDark ? AppTheme.dangerRed.withOpacity(0.12) : const Color(0xFFFEF2F2)),
                            side: BorderSide(
                              color: _isAlarmMuted
                                  ? (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1))
                                  : (isDark ? AppTheme.dangerRed.withOpacity(0.6) : const Color(0xFFFCA5A5)),
                              width: 1.5,
                            ),
                            minimumSize: const Size(double.infinity, 48),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: Icon(
                            _isAlarmMuted ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                            size: 20,
                            color: _isAlarmMuted
                                ? (isDark ? AppTheme.textSecondary : const Color(0xFF475569))
                                : (isDark ? AppTheme.dangerRed : const Color(0xFFDC2626)),
                          ),
                          label: Text(
                            _isAlarmMuted
                                ? tr('Bunyikan Sirine Kembali', 'Resume Alert Siren')
                                : tr('Matikan Suara Alarm Sirine', 'Mute Alert Siren'),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: _isAlarmMuted
                                  ? (isDark ? AppTheme.textSecondary : const Color(0xFF475569))
                                  : (isDark ? Colors.white : const Color(0xFFB91C1C)),
                            ),
                          ),
                          onPressed: () async {
                            if (_isAlarmMuted) {
                              await AlarmPlayerService.playSiren(lockHardwareVolume: false, force: true);
                              if (!mounted || !context.mounted) return;
                              setState(() => _isAlarmMuted = false);
                              AppNotification.showWarning(
                                context,
                                tr('Sirine Dinyalakan', 'Siren Resumed'),
                                subtitle: tr(
                                  'Suara sirine peringatan kembali aktif.',
                                  'The alert siren is active again.',
                                ),
                              );
                            } else {
                              await AlarmPlayerService.stopSiren();
                              if (!mounted || !context.mounted) return;
                              setState(() => _isAlarmMuted = true);
                              AppNotification.showInfo(
                                context,
                                tr('Sirine Dimatikan', 'Siren Muted'),
                                subtitle: tr(
                                  'Suara sirine peringatan telah dimatikan.',
                                  'The alert siren has been muted.',
                                ),
                              );
                            }
                          },
                        ),
                      ),
                      if (_isAntiAlarmBypassed) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: const Color(0xFFEF4444).withValues(alpha: 0.35),
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.volume_off_rounded, size: 14, color: Color(0xFFDC2626)),
                              const SizedBox(width: 6),
                              Text(
                                tr(
                                  'DEBUG: Anti-Alarm Aktif (Sirine Dibisukan Otomatis)',
                                  'DEBUG: Anti-Alarm Active (Siren Auto-Muted)',
                                ),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        tr(
                          'Tip: Kamu juga bisa mengecilkan suara sirine langsung lewat tombol volume HP.',
                          'Tip: You can also lower the siren volume using your phone\'s volume buttons.',
                        ),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: isDark ? AppTheme.textSecondary.withOpacity(0.7) : const Color(0xFF94A3B8),
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Bottom Action: Return to Exam Home List (Preserves Login Session!)
                      TextButton.icon(
                        onPressed: _returnToExamList,
                        icon: Icon(
                          Icons.arrow_back_rounded,
                          size: 16,
                          color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B),
                        ),
                        label: Text(
                          tr('Kembali ke Beranda Ujian', 'Back to Exam Home'),
                          style: TextStyle(
                            color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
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
  }
}
