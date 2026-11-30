import 'dart:async';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../config/routes.dart';
import '../../core/api/api_client.dart';
import '../../core/api/endpoints.dart';
import '../../core/auth/token_storage.dart';
import '../../core/i18n/locale_controller.dart';
import '../../core/lockdown/cheat_reporter.dart';
import '../../core/lockdown/volume_lock_service.dart';
import '../../core/notifications/exam_reminder_service.dart';
import '../../core/update/app_update_service.dart';
import '../../shared/dialogs/change_password_dialog.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/utils/format_utils.dart';
import '../../shared/widgets/app_exit_dialog.dart';
import '../../shared/widgets/app_notification.dart';
import '../../shared/widgets/fluid_curved_bottom_bar.dart';
import '../../shared/widgets/shiei_brand_logo.dart';
import '../../shared/widgets/shiei_skeleton.dart';
import '../tour/app_tour_dialog.dart';
import '../update/app_update_dialog.dart';
import 'exam_list_controller.dart';
import 'integrity_line_chart.dart';

class ExamListScreen extends StatefulWidget {
  const ExamListScreen({super.key});

  @override
  State<ExamListScreen> createState() => _ExamListScreenState();
}

class _ExamListScreenState extends State<ExamListScreen> {
  final _controller = ExamListController();
  final _api = ApiClient();
  int _currentTabIndex = 0;
  bool _hasCheckedStartupFlow = false;

  bool _isAudioFeedbackEnabled = true;

  final TextEditingController _examSearchController = TextEditingController();
  String _examSearchQuery = '';

  final TextEditingController _historySearchController = TextEditingController();
  String _historySearchQuery = '';
  int? _selectedIntegrityBarIndex;

  late final TourTargetKeys _tourKeys = TourTargetKeys();

  @override
  void initState() {
    super.initState();
    AppExitDialog.resetLock();
    _controller.loadExams();
    CheatReporter.flushPendingViolations();
    _loadAudioFeedback();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ExamReminderService.requestPermission();
      _handleStartupFlow();
    });
  }

  Future<void> _loadAudioFeedback() async {
    final enabled = await TokenStorage.isAudioFeedbackEnabled();
    if (mounted) setState(() => _isAudioFeedbackEnabled = enabled);
  }

  void _handleStartupFlow() {
    if (_hasCheckedStartupFlow) return;
    _hasCheckedStartupFlow = true;

    Future.delayed(const Duration(milliseconds: 600), () async {
      if (!mounted) return;

      // 1. Version tracking
      final currentVersion = AppUpdateService.currentAppVersion;
      await TokenStorage.setLastAppVersion(currentVersion);
      await TokenStorage.setFirstOpenDone();

      // 2. Check for available updates from server first
      AppUpdateInfo? updateInfo;
      try {
        updateInfo = await AppUpdateService.instance.checkForUpdate();
      } catch (_) {}

      if (!mounted) return;

      // If there is an app update, show update dialog only! The tour must not show.
      if (updateInfo != null &&
          (AppUpdateService.instance.isForceUpdateRequired(updateInfo) ||
              updateInfo.hasUpdate)) {
        AppUpdateDialog.show(context, updateInfo);
        return;
      }

      // 3. Tour check: Strictly 1x Per Account!
      final isTourCompleted = await TokenStorage.isMobileTourCompleted();
      if (!isTourCompleted && mounted) {
        AppTourDialog.show(
          context,
          targetKeys: _tourKeys,
          forceShow: false,
          onSwitchTab: (index) {
            if (mounted) {
              setState(() => _currentTabIndex = index);
              if (index == 1 && !_controller.hasLoadedHistory) {
                _controller.loadHistory(isManualRefresh: false);
              } else if (index == 2 && _controller.currentUser == null) {
                _controller.refreshProfile(isManualRefresh: false);
              }
            }
          },
          onComplete: () {
            if (mounted) setState(() => _currentTabIndex = 0);
          },
        );
      }
    });
  }

  @override
  void dispose() {
    _examSearchController.dispose();
    _historySearchController.dispose();
    _controller.dispose();
    super.dispose();
  }

  String _formatLockReason(String? reason) {
    if (reason == null || reason.trim().isEmpty) {
      return tr(
        'Sesi ujian terkunci karena pelanggaran keamanan. Silakan temui pengawas di ruang ujian untuk membuka kunci.',
        'Exam session locked due to a security violation. Please see the proctor in the exam room to unlock.',
      );
    }
    final r = reason.trim();
    if (r.contains('Exam session is locked') || r.contains('security violation')) {
      return tr(
        'Sesi ujian terkunci karena pelanggaran keamanan. Silakan temui pengawas di ruang ujian untuk membuka kunci.',
        'Exam session locked due to a security violation. Please see the proctor in the exam room to unlock.',
      );
    }
    switch (r) {
      case 'screenshot_attempt':
        return tr(
          'Percobaan tangkapan layar (screenshot) terdeteksi. Temui pengawas untuk membuka.',
          'Screenshot attempt detected. See the proctor to unlock.',
        );
      case 'app_minimize':
        return tr(
          'Meninggalkan atau meminimalkan aplikasi ujian. Temui pengawas untuk membuka.',
          'Left or minimized the exam app. See the proctor to unlock.',
        );
      case 'tab_switch':
      case 'loss_of_focus':
        return tr(
          'Aplikasi kehilangan fokus utama. Temui pengawas untuk membuka.',
          'App lost primary focus. See the proctor to unlock.',
        );
      case 'split_screen':
        return tr(
          'Layar terbelah (split screen) terdeteksi. Temui pengawas untuk membuka.',
          'Split screen detected. See the proctor to unlock.',
        );
      case 'bluetooth_enabled':
        return tr(
          'Koneksi Bluetooth aktif saat ujian. Temui pengawas untuk membuka.',
          'Bluetooth enabled during exam. See the proctor to unlock.',
        );
      case 'external_display':
        return tr(
          'Layar eksternal tersambung ke perangkat. Temui pengawas untuk membuka.',
          'External display connected to device. See the proctor to unlock.',
        );
      case 'overlay_detected':
        return tr(
          'Aplikasi mengambang atau panel notifikasi ditarik. Temui pengawas untuk membuka.',
          'Floating app or notification shade detected. See the proctor to unlock.',
        );
      case 'notification_pulldown':
        return tr(
          'Panel notifikasi sistem ditarik ke bawah. Temui pengawas untuk membuka.',
          'System notification shade pulled down. See the proctor to unlock.',
        );
      case 'volume_tamper':
        return tr(
          'Manipulasi volume suara terdeteksi. Temui pengawas untuk membuka.',
          'Audio volume tampering detected. See the proctor to unlock.',
        );
      default:
        return r;
    }
  }

  /**
   * Pre-Flight Diagnostic Check:
   * Scans 5 security & hardware parameters before permitting student to enter an exam:
   * 1. Bluetooth (must be completely OFF)
   * 2. Battery (must be >= 20% to prevent mid-exam power cuts)
   * 3. Hardware Volume (100% capacity locked)
   * 4. Kiosk Pinning / Overlay Protection (Ready)
   * 5. Server Latency / Ping (School network stability)
   */
  Future<void> _showPreFlightDiagnosticsModal(Map<String, dynamic> exam) async {
    bool isBtOff = false;
    bool isNoCallActive = true;
    bool isNoExternalDisplay = true;
    bool isNoUsbDebugging = true;
    bool isUsbDebuggingDetected = false;
    bool isUsbHostConnected = false;
    bool isDeviceIntegrityOk = true;
    String integrityReason = '';
    int brightnessPercent = 50;
    bool isBrightnessOk = true;
    int batteryLevel = 100;
    bool isCharging = false;
    bool isBatteryOk = true;
    bool isVolumeReady = false;
    bool isOverlayReady = false;
    String? overlayReason;
    bool isServerOk = false;
    int latencyMs = 0;
    bool isChecking = true;
    int currentStep = 0; // 0..9 for each parameter, 10 when complete
    bool isInspecting = false;
    bool hasAutoStarted = false;

    final bool? proceeded = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 600),
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            Future<void> runInspection({bool resetTouch = false}) async {
              if (isInspecting) return;
              isInspecting = true;

              setModalState(() {
                isChecking = true;
                currentStep = 0;
                isBtOff = false;
                isNoCallActive = true;
                isNoExternalDisplay = true;
                isNoUsbDebugging = true;
                isUsbDebuggingDetected = false;
                isUsbHostConnected = false;
                isDeviceIntegrityOk = true;
                integrityReason = '';
                isBrightnessOk = true;
                isBatteryOk = true;
                isVolumeReady = false;
                isOverlayReady = false;
                overlayReason = null;
                isServerOk = false;
              });

              // Only reset touch tracking if explicitly requested by manual rescan
              if (resetTouch) {
                await VolumeLockService.resetOverlayTouchDetection();
              }

              // Brief yield for smooth bottom-sheet entrance
              await Future.delayed(const Duration(milliseconds: 40));

              // Step 0: Bluetooth check (Must be OFF)
              try {
                final btEnabled = await VolumeLockService.isBluetoothEnabled();
                isBtOff = !btEnabled;
              } catch (_) {
                isBtOff = false;
              }
              if (!modalCtx.mounted) {
                isInspecting = false;
                return;
              }
              setModalState(() => currentStep = 1);
              await Future.delayed(const Duration(milliseconds: 50));

              // Step 1: Active Call check (Anti-Jockey)
              try {
                final isCallActive = await VolumeLockService.isPhoneCallActive();
                isNoCallActive = !isCallActive;
                final examId = exam['id'];
                if (examId != null) {
                  try {
                    await _api.post(
                      ApiEndpoints.phoneCallStatus,
                      data: {
                        'link_id': examId,
                        'is_on_call': isCallActive,
                      },
                    );
                  } catch (_) {}
                }
              } catch (_) {
                isNoCallActive = true;
              }
              if (!modalCtx.mounted) {
                isInspecting = false;
                return;
              }
              setModalState(() => currentStep = 2);
              await Future.delayed(const Duration(milliseconds: 50));

              // Step 2: External Display check (HDMI / Mirroring)
              try {
                final hasExternal = await VolumeLockService.isExternalDisplayConnected();
                isNoExternalDisplay = !hasExternal;
              } catch (_) {
                isNoExternalDisplay = true;
              }
              if (!modalCtx.mounted) {
                isInspecting = false;
                return;
              }
              setModalState(() => currentStep = 3);
              await Future.delayed(const Duration(milliseconds: 50));

              // Step 3: USB Debugging Check (Active Host Link Detection)
              try {
                final usbStatus = await VolumeLockService.getUsbDebuggingStatus();
                final isAdb = usbStatus['isAdbEnabled'] ?? false;
                final isUsbConnected = usbStatus['isUsbConnected'] ?? false;
                final isAdbActiveWithHost = usbStatus['isAdbActiveWithHost'] ?? false;

                isUsbDebuggingDetected = isAdb;
                isUsbHostConnected = isUsbConnected;

                if (kDebugMode) {
                  // Mode developer (debug build): selalu di-bypass agar proses development lancar
                  isNoUsbDebugging = true;
                } else {
                  // Mode release (siswa):
                  // HANYA dilarang jika kabel USB SEDANG terhubung ke komputer/laptop!
                  // Jika USB debugging ON di setelan tapi kabel TIDAK dicolok ke PC, TETAP LOLOS (Aman).
                  isNoUsbDebugging = !isAdbActiveWithHost;
                }
              } catch (_) {
                isNoUsbDebugging = true;
              }
              if (!modalCtx.mounted) {
                isInspecting = false;
                return;
              }
              setModalState(() => currentStep = 4);
              await Future.delayed(const Duration(milliseconds: 50));

              // Step 4: Security & System Integrity Check (Root, Frida, App Signature)
              try {
                final integrity = await VolumeLockService.checkSecurityIntegrity();
                final bool isDebug = integrity['isDebug'] == true;
                final bool isRoot = integrity['isRooted'] == true;
                final bool isFrida = integrity['isFrida'] == true;
                final bool isSigValid = integrity['isSignatureValid'] == true;

                if (isDebug) {
                  isDeviceIntegrityOk = true;
                } else {
                  isDeviceIntegrityOk = !isRoot && !isFrida && isSigValid;
                  if (isRoot) {
                    integrityReason = tr('Perangkat Root terdeteksi', 'Rooted device detected');
                  } else if (isFrida) {
                    integrityReason = tr('Frida hooking terdeteksi', 'Frida hooking detected');
                  } else if (!isSigValid) {
                    integrityReason = tr('Tanda tangan aplikasi tidak resmi', 'Unofficial app signature');
                  }
                }
              } catch (_) {
                isDeviceIntegrityOk = true;
              }
              if (!modalCtx.mounted) {
                isInspecting = false;
                return;
              }
              setModalState(() => currentStep = 5);
              await Future.delayed(const Duration(milliseconds: 50));

              // Step 5: Screen Brightness check (Must be >= 40% minimum)
              try {
                final brightness = await VolumeLockService.getScreenBrightness();
                brightnessPercent = brightness;
                isBrightnessOk = (brightness >= 40);
              } catch (_) {
                brightnessPercent = 50;
                isBrightnessOk = true;
              }
              if (!modalCtx.mounted) {
                isInspecting = false;
                return;
              }
              setModalState(() => currentStep = 6);
              await Future.delayed(const Duration(milliseconds: 50));

              // Step 6: Battery & Charging check
              try {
                final bat = await VolumeLockService.getBatteryLevel();
                final devCharging = await VolumeLockService.isDeviceCharging();
                batteryLevel = bat;
                isCharging = devCharging;
                isBatteryOk = true; // Non-blocking: warning popup handled upon launch
              } catch (_) {
                batteryLevel = 100;
                isCharging = false;
                isBatteryOk = true;
              }
              if (!modalCtx.mounted) {
                isInspecting = false;
                return;
              }
              setModalState(() => currentStep = 7);
              await Future.delayed(const Duration(milliseconds: 50));

              // Step 7: Force volume
              try {
                await VolumeLockService.forceMaxVolume();
                isVolumeReady = true;
              } catch (_) {
                isVolumeReady = true;
              }
              if (!modalCtx.mounted) {
                isInspecting = false;
                return;
              }
              setModalState(() => currentStep = 8);
              await Future.delayed(const Duration(milliseconds: 50));

              // Step 8: Overlay, PiP & Floating Window protection
              try {
                await VolumeLockService.setOverlayProtection(true);
                final overlayResult = await VolumeLockService.detectFloatingWindowOrOverlay();
                final bool hasOverlay = overlayResult['has_overlay'] == true;
                if (hasOverlay) {
                  isOverlayReady = false;
                  overlayReason = overlayResult['reason']?.toString() ??
                      tr(
                        'Tutup jendela mengambang / PiP sebelum ujian',
                        'Close floating window / PiP before the exam',
                      );
                } else {
                  isOverlayReady = true;
                  overlayReason = null;
                }
              } catch (_) {
                isOverlayReady = true;
                overlayReason = null;
              }
              if (!modalCtx.mounted) {
                isInspecting = false;
                return;
              }
              setModalState(() => currentStep = 9);
              await Future.delayed(const Duration(milliseconds: 50));

              // Step 9: Server latency ping
              final sw = Stopwatch()..start();
              try {
                await _api.get(ApiEndpoints.studentExams);
                sw.stop();
                latencyMs = sw.elapsedMilliseconds;
                isServerOk = true;
              } catch (_) {
                sw.stop();
                latencyMs = sw.elapsedMilliseconds;
                isServerOk = false;
              }

              if (modalCtx.mounted) {
                setModalState(() {
                  currentStep = 10;
                  isChecking = false;
                });
              }
              isInspecting = false;
            }

            // Run initial check once modal mounts (strictly single trigger)
            if (!hasAutoStarted) {
              hasAutoStarted = true;
              WidgetsBinding.instance.addPostFrameCallback((_) => runInspection());
            }

            final bool allPassed = isBtOff &&
                isNoCallActive &&
                isNoExternalDisplay &&
                isNoUsbDebugging &&
                isDeviceIntegrityOk &&
                isBrightnessOk &&
                isBatteryOk &&
                isVolumeReady &&
                isOverlayReady &&
                isServerOk;

            final isDark = AppTheme.isDark(modalCtx);
            final sheetBg = isDark ? AppTheme.surfaceDark : Colors.white;
            final sheetBorder = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
            final handleColor = isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1);
            final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
            final descColor = isDark ? Colors.white70 : const Color(0xFF475569);
            final listBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
            final listBorder = isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
            final listDivider = isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);

            return Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) async {
                if (!isChecking) {
                  final check = await VolumeLockService.detectFloatingWindowOrOverlay();
                  if (check['has_overlay'] == true && isOverlayReady) {
                    if (modalCtx.mounted) {
                      setModalState(() {
                        isOverlayReady = false;
                        overlayReason = check['reason']?.toString() ??
                            tr(
                              'Jendela mengambang terdeteksi di atas layar',
                              'Floating window detected over the screen',
                            );
                      });
                    }
                  }
                }
              },
              child: Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              decoration: BoxDecoration(
                color: sheetBg,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(
                  top: BorderSide(color: sheetBorder, width: 1.5),
                ),
                boxShadow: isDark
                    ? null
                    : [
                        const BoxShadow(
                          color: Color(0x180F172A),
                          blurRadius: 24,
                          offset: Offset(0, -6),
                        ),
                      ],
              ),
              child: SafeArea(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.of(modalCtx).size.height * 0.88),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    // Handle pill
                    Center(
                      child: Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: handleColor,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Title Header with Shiei-kun Scanner Mascot
                    Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppTheme.primaryShiei.withOpacity(0.12),
                            border: Border.all(
                              color: AppTheme.primaryShiei.withOpacity(0.6),
                              width: 1.8,
                            ),
                          ),
                          child: const Center(
                            child: Icon(
                              Icons.security_rounded,
                              color: AppTheme.primaryGlow,
                              size: 20,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    tr('Diagnostik Kesiapan Ujian', 'Exam Readiness Diagnostics'),
                                    style: TextStyle(color: titleColor, fontSize: 16, fontWeight: FontWeight.bold),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isChecking
                                          ? const Color(0xFFF59E0B).withOpacity(0.15)
                                          : (allPassed
                                              ? AppTheme.accentGreen.withOpacity(0.15)
                                              : AppTheme.dangerRed.withOpacity(0.15)),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      isChecking
                                          ? '${tr('MEMERIKSA', 'CHECKING')} ${currentStep < 10 ? currentStep + 1 : 10}/10...'
                                          : (allPassed
                                              ? tr('SIAP UJIAN', 'READY')
                                              : tr('BELUM SIAP', 'NOT READY')),
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.bold,
                                        color: isChecking
                                            ? const Color(0xFFF59E0B)
                                            : (allPassed ? AppTheme.accentGreen : AppTheme.dangerRed),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                exam['title'] ?? tr('Pemeriksaan Kesiapan Ujian', 'Exam Readiness Check'),
                                style: TextStyle(color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B), fontSize: 12),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    Text(
                      tr(
                        'Sistem sedang memeriksa kondisi HP dan ketentuan ujian agar kamu dapat mengerjakan ujian dengan tertib dan lancar:',
                        'The system is checking your device and exam requirements so you can take the exam smoothly:',
                      ),
                      style: TextStyle(color: descColor, fontSize: 12, height: 1.4),
                    ),
                    const SizedBox(height: 14),

                    // Diagnostic Items List
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: listBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: listBorder),
                      ),
                      child: Column(
                        children: [
                          _buildDiagnosticRow(
                            icon: Icons.bluetooth_disabled_rounded,
                            title: tr('Koneksi Bluetooth', 'Bluetooth Connection'),
                            subtitle: currentStep == 0 && isChecking
                                ? tr('Memeriksa hardware...', 'Checking hardware...')
                                : (currentStep < 0
                                    ? tr('Menunggu antrean...', 'Waiting in queue...')
                                    : (isBtOff
                                        ? tr('MATI (Sesuai Standar)', 'OFF (Compliant)')
                                        : tr('DILARANG! Harap matikan Bluetooth', 'PROHIBITED! Please turn off Bluetooth'))),
                            isPassed: isBtOff,
                            isLoading: isChecking && currentStep == 0,
                            isPending: isChecking && currentStep < 0,
                            isDark: isDark,
                            onTap: !isBtOff ? () => VolumeLockService.openBluetoothSettings() : null,
                          ),
                          Divider(color: listDivider, height: 1),
                          _buildDiagnosticRow(
                            icon: Icons.phone_disabled_rounded,
                            title: tr('Panggilan Telepon & Suara (VoIP)', 'Phone & Voice Calls (VoIP)'),
                            subtitle: currentStep == 1 && isChecking
                                ? tr('Memeriksa panggilan seluler & VoIP (WhatsApp/Discord)...', 'Checking cellular & VoIP calls (WhatsApp/Discord)...')
                                : (currentStep < 1
                                    ? tr('Menunggu antrean...', 'Waiting in queue...')
                                    : (isNoCallActive
                                        ? tr('TIDAK ADA PANGGILAN (Aman)', 'NO ACTIVE CALLS (Safe)')
                                        : tr('DILARANG! Tutup panggilan seluler / WhatsApp sebelum ujian', 'PROHIBITED! End cellular / WhatsApp calls before the exam'))),
                            isPassed: isNoCallActive,
                            isLoading: isChecking && currentStep == 1,
                            isPending: isChecking && currentStep < 1,
                            isDark: isDark,
                          ),
                          Divider(color: listDivider, height: 1),
                          _buildDiagnosticRow(
                            icon: Icons.tv_off_rounded,
                            title: tr('Layar Eksternal & Mirroring', 'External Display & Mirroring'),
                            subtitle: currentStep == 2 && isChecking
                                ? tr('Memeriksa display...', 'Checking display...')
                                : (currentStep < 2
                                    ? tr('Menunggu antrean...', 'Waiting in queue...')
                                    : (isNoExternalDisplay
                                        ? tr('TIDAK TERHUBUNG (Aman)', 'NOT CONNECTED (Safe)')
                                        : tr('DILARANG! Lepas kabel display/mirroring', 'PROHIBITED! Disconnect display cable/mirroring'))),
                            isPassed: isNoExternalDisplay,
                            isLoading: isChecking && currentStep == 2,
                            isPending: isChecking && currentStep < 2,
                            isDark: isDark,
                          ),
                          Divider(color: listDivider, height: 1),
                          _buildDiagnosticRow(
                            icon: Icons.usb_off_rounded,
                            title: tr('USB Debugging (Mode Pengembang)', 'USB Debugging (Developer Mode)'),
                            subtitle: currentStep == 3 && isChecking
                                ? tr('Memeriksa status sambungan USB...', 'Checking USB connection status...')
                                : (currentStep < 3
                                    ? tr('Menunggu antrean...', 'Waiting in queue...')
                                    : (kDebugMode
                                        ? (isUsbDebuggingDetected
                                            ? tr('Mode Debug Developer (Bypass Aktif)', 'Developer Debug Mode (Bypass Active)')
                                            : tr('NONAKTIF (Sesuai Standar)', 'DISABLED (Compliant)'))
                                        : (isNoUsbDebugging
                                            ? (isUsbDebuggingDetected
                                                ? tr('Opsi Pengembang Aktif (Kabel Tidak Terhubung — Aman)', 'Developer Options On (Cable Disconnected — Safe)')
                                                : tr('NONAKTIF (Sesuai Standar)', 'DISABLED (Compliant)'))
                                            : tr('DILARANG! Terhubung ke PC. Cabut Kabel USB.', 'PROHIBITED! Connected to PC. Unplug USB cable.')))),
                            isPassed: isNoUsbDebugging,
                            isLoading: isChecking && currentStep == 3,
                            isPending: isChecking && currentStep < 3,
                            isDark: isDark,
                            onTap: !isNoUsbDebugging ? () => VolumeLockService.openDeveloperSettings() : null,
                          ),
                          Divider(color: listDivider, height: 1),
                          _buildDiagnosticRow(
                            icon: Icons.verified_user_rounded,
                            title: tr('Integritas Sistem & Anti-Mod', 'System Integrity & Anti-Tamper'),
                            subtitle: currentStep == 4 && isChecking
                                ? tr('Memverifikasi keaslian sistem...', 'Verifying system authenticity...')
                                : (currentStep < 4
                                    ? tr('Menunggu antrean...', 'Waiting in queue...')
                                    : (isDeviceIntegrityOk
                                        ? tr('TERVERIFIKASI RESMI (Aman)', 'OFFICIALLY VERIFIED (Safe)')
                                        : '${tr('DILARANG!', 'PROHIBITED!')} $integrityReason')),
                            isPassed: isDeviceIntegrityOk,
                            isLoading: isChecking && currentStep == 4,
                            isPending: isChecking && currentStep < 4,
                            isDark: isDark,
                          ),
                          Divider(color: listDivider, height: 1),
                          _buildDiagnosticRow(
                            icon: Icons.brightness_high_rounded,
                            title: tr('Kecerahan Layar (Min. 40%)', 'Screen Brightness (Min. 40%)'),
                            subtitle: currentStep == 5 && isChecking
                                ? tr('Memeriksa sensor kecerahan...', 'Checking brightness sensor...')
                                : (currentStep < 5
                                    ? tr('Menunggu antrean...', 'Waiting in queue...')
                                    : (isBrightnessOk
                                        ? '$brightnessPercent% (${tr('Sesuai Standar', 'Compliant')} ≥ 40%)'
                                        : '$brightnessPercent% (${tr('Terlalu Redup! Harap naikkan ≥ 40%', 'Too Dim! Please raise to ≥ 40%')})')),
                            isPassed: isBrightnessOk,
                            isLoading: isChecking && currentStep == 5,
                            isPending: isChecking && currentStep < 5,
                            isDark: isDark,
                          ),
                          Divider(color: listDivider, height: 1),
                          _buildDiagnosticRow(
                            icon: isCharging
                                ? Icons.battery_charging_full_rounded
                                : (batteryLevel != -1 && batteryLevel <= 25
                                    ? Icons.battery_alert_rounded
                                    : Icons.battery_std_rounded),
                            title: tr('Kapasitas Baterai & Daya', 'Battery Capacity & Power'),
                            subtitle: currentStep == 6 && isChecking
                                ? tr('Memeriksa daya...', 'Checking power...')
                                : (currentStep < 6
                                    ? tr('Menunggu antrean...', 'Waiting in queue...')
                                    : (batteryLevel == -1
                                        ? tr('Baterai Siaga', 'Battery Ready')
                                        : isCharging
                                            ? '$batteryLevel% (${tr('Sedang Mengisi Daya — Aman', 'Charging — Safe')})'
                                            : (batteryLevel <= 25
                                                ? '$batteryLevel% (${tr('Peringatan Baterai Rendah ≤ 25%', 'Low Battery Warning ≤ 25%')})'
                                                : '$batteryLevel% (${tr('Baterai Aman', 'Battery Safe')})'))),
                            isPassed: true,
                            isWarning: !isCharging && batteryLevel != -1 && batteryLevel <= 25,
                            isLoading: isChecking && currentStep == 6,
                            isPending: isChecking && currentStep < 6,
                            isDark: isDark,
                          ),
                          Divider(color: listDivider, height: 1),
                          _buildDiagnosticRow(
                            icon: Icons.volume_up_rounded,
                            title: tr('Audio & Sirene Kiosk', 'Audio & Kiosk Siren'),
                            subtitle: currentStep == 7 && isChecking
                                ? tr('Menyiapkan volume...', 'Preparing volume...')
                                : (currentStep < 7
                                    ? tr('Menunggu antrean...', 'Waiting in queue...')
                                    : (isVolumeReady
                                        ? tr('Volume 100% Siaga (Sirene Siap)', '100% Volume Ready (Siren Armed)')
                                        : tr('DILARANG! Volume Belum Maksimal / Izin Dibutuhkan', 'PROHIBITED! Volume Not Max / Permission Required'))),
                            isPassed: isVolumeReady,
                            isLoading: isChecking && currentStep == 7,
                            isPending: isChecking && currentStep < 7,
                            isDark: isDark,
                          ),
                          Divider(color: listDivider, height: 1),
                          _buildDiagnosticRow(
                            icon: Icons.picture_in_picture_alt_rounded,
                            title: tr('Anti-Overlay & Jendela Mengambang', 'Anti-Overlay & Floating Windows'),
                            subtitle: currentStep == 8 && isChecking
                                ? tr('Memindai jendela mengambang & PiP...', 'Scanning floating windows & PiP...')
                                : (currentStep < 8
                                    ? tr('Menunggu antrean...', 'Waiting in queue...')
                                    : (isOverlayReady
                                        ? tr('Mode Kiosk Bersih (Bebas Overlay / PiP)', 'Clean Kiosk Mode (No Overlay / PiP)')
                                        : '${tr('DILARANG!', 'PROHIBITED!')} ${overlayReason ?? tr("Jendela Mengambang / PiP Terdeteksi!", "Floating Window / PiP Detected!")}')),
                            isPassed: isOverlayReady,
                            isLoading: isChecking && currentStep == 8,
                            isPending: isChecking && currentStep < 8,
                            isDark: isDark,
                            onTap: !isOverlayReady ? () => VolumeLockService.openOverlaySettings() : null,
                          ),
                          Divider(color: listDivider, height: 1),
                          _buildDiagnosticRow(
                            icon: Icons.wifi_rounded,
                            title: tr('Koneksi Server', 'Server Connection'),
                            subtitle: currentStep == 9 && isChecking
                                ? tr('Menguji latensi...', 'Testing latency...')
                                : (currentStep < 9
                                    ? tr('Menunggu antrean...', 'Waiting in queue...')
                                    : (isServerOk
                                        ? '${latencyMs}ms (${tr('Koneksi Stabil', 'Stable Connection')})'
                                        : tr('DILARANG! Koneksi Terganggu (Gagal Menghubungi Server)', 'PROHIBITED! Connection Unstable (Cannot Reach Server)'))),
                            isPassed: isServerOk,
                            isLoading: isChecking && currentStep == 9,
                            isPending: isChecking && currentStep < 9,
                            isDark: isDark,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Action Buttons
                    Row(
                      children: [
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
                            backgroundColor: isDark ? Colors.transparent : const Color(0xFFF1F5F9),
                            side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: isChecking ? null : () => runInspection(resetTouch: true),
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: Text(tr('Pindai Ulang', 'Rescan'), style: const TextStyle(fontSize: 12)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: allPassed ? AppTheme.accentGreen : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                              foregroundColor: allPassed ? Colors.white : (isDark ? Colors.white60 : const Color(0xFF94A3B8)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              elevation: allPassed ? 4 : 0,
                            ),
                            onPressed: (allPassed && !isChecking)
                                ? () async {
                                    // 1. Final security re-verification of overlays and floating windows
                                    final overlayCheck = await VolumeLockService.detectFloatingWindowOrOverlay();
                                    if (overlayCheck['has_overlay'] == true) {
                                      if (modalCtx.mounted) {
                                        setModalState(() {
                                          isOverlayReady = false;
                                          overlayReason = overlayCheck['reason']?.toString() ??
                                              tr('Jendela mengambang terdeteksi', 'Floating window detected');
                                        });
                                        AppNotification.showError(
                                          modalCtx,
                                          tr('Aplikasi Mengambang Terdeteksi!', 'Floating App Detected!'),
                                          subtitle: overlayCheck['reason']?.toString() ??
                                              tr(
                                                'Tutup semua jendela mengambang, bubble chat, atau split screen sebelum masuk ujian.',
                                                'Close all floating windows, chat bubbles, or split screen before entering the exam.',
                                              ),
                                        );
                                      }
                                      return;
                                    }

                                    // 2. Final Bluetooth re-verification
                                    final btActive = await VolumeLockService.isBluetoothEnabled();
                                    if (btActive) {
                                      if (modalCtx.mounted) {
                                        setModalState(() {
                                          isBtOff = false;
                                        });
                                        AppNotification.showError(
                                          modalCtx,
                                          tr('Koneksi Bluetooth Aktif!', 'Bluetooth Is Enabled!'),
                                          subtitle: tr(
                                            'Matikan Bluetooth sebelum melanjutkan masuk ke ujian.',
                                            'Turn off Bluetooth before entering the exam.',
                                          ),
                                        );
                                      }
                                      return;
                                    }

                                    // 3. Final Phone Call re-verification
                                    final callActive = await VolumeLockService.isPhoneCallActive();
                                    final examId = exam['id'];
                                    if (examId != null) {
                                      try {
                                        await _api.post(
                                          ApiEndpoints.phoneCallStatus,
                                          data: {
                                            'link_id': examId,
                                            'is_on_call': callActive,
                                          },
                                        );
                                      } catch (_) {}
                                    }
                                    if (callActive) {
                                      if (modalCtx.mounted) {
                                        setModalState(() {
                                          isNoCallActive = false;
                                        });
                                        AppNotification.showError(
                                          modalCtx,
                                          tr('Panggilan Suara Aktif!', 'Active Voice Call!'),
                                          subtitle: tr(
                                            'Tutup panggilan telepon sebelum masuk ke ruang ujian.',
                                            'End the phone call before entering the exam room.',
                                          ),
                                        );
                                      }
                                      return;
                                    }

                                    final currentNet = await VolumeLockService.getNetworkType();
                                    if (currentNet == 'none') {
                                      if (modalCtx.mounted) {
                                        AppNotification.showWarning(
                                          modalCtx,
                                          tr('Koneksi Internet Terputus', 'Internet Disconnected'),
                                          subtitle: tr(
                                            'Perangkat tidak terhubung ke jaringan. Sambungkan Wi-Fi atau data sebelum masuk ujian.',
                                            'Device is not connected to a network. Connect to Wi-Fi or mobile data before entering the exam.',
                                          ),
                                        );
                                      }
                                      return;
                                    }

                                    if (!isCharging && batteryLevel != -1 && batteryLevel <= 25) {
                                      final shouldProceed = await _confirmLowBatteryProceed(modalCtx, batteryLevel);
                                      if (!shouldProceed) return;
                                    }

                                    Navigator.pop(ctx, true);
                                    // Allow bottom sheet dismissal animation to finish smoothly
                                    // before transitioning to the exam screen
                                    await Future.delayed(const Duration(milliseconds: 250));
                                    if (mounted) {
                                      _processExamLaunch(exam);
                                    }
                                  }
                                : null,
                            icon: Icon(allPassed ? Icons.play_arrow_rounded : Icons.lock_rounded, size: 18),
                            label: Text(
                              allPassed
                                  ? tr('Siap, Lanjut Masuk Ujian', 'Ready, Enter Exam')
                                  : tr('Syarat Belum Terpenuhi', 'Requirements Not Met'),
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
    );
  },
);
    if (proceeded != true) {
      await VolumeLockService.stopVolumeLock();
    }
  }

  Future<bool> _confirmLowBatteryProceed(BuildContext context, int batteryLevel) async {
    final isDark = AppTheme.isDark(context);
    final proceed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dlgCtx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        actionsPadding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.battery_alert_rounded, color: Color(0xFFF59E0B), size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                tr('Peringatan Baterai Rendah', 'Low Battery Warning'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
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
                'Sisa daya baterai perangkat Anda saat ini $batteryLevel% dan tidak sedang diisi daya.',
                'Your device battery is currently at $batteryLevel% and is not charging.',
              ),
              style: TextStyle(
                fontSize: 13.5,
                color: isDark ? Colors.white70 : const Color(0xFF334155),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : const Color(0xFFFEF3C7).withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark ? const Color(0xFF475569) : const Color(0xFFFDE68A),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline_rounded, color: Color(0xFFF59E0B), size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr(
                        'Ujian berjalan dalam mode kiosk layar penuh yang mengonsumsi daya lebih banyak. Sangat disarankan menyambungkan charger.',
                        'The exam runs in fullscreen kiosk mode which uses more power. Connecting a charger is strongly recommended.',
                      ),
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.4,
                        color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF92400E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              tr(
                'Apakah Anda yakin ingin tetap melanjutkan ujian?',
                'Are you sure you want to continue with the exam?',
              ),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
            onPressed: () => Navigator.pop(dlgCtx, false),
            child: Text(
              tr('Cas Dulu / Batal', 'Charge First / Cancel'),
              style: TextStyle(
                color: isDark ? Colors.white60 : const Color(0xFF64748B),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF59E0B),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              elevation: 0,
            ),
            onPressed: () => Navigator.pop(dlgCtx, true),
            child: Text(tr('Tetap Lanjut Ujian', 'Continue Exam Anyway'), style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    return proceed == true;
  }

  Widget _buildDiagnosticRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool isPassed,
    required bool isLoading,
    bool isPending = false,
    bool isWarning = false,
    bool isDark = true,
    VoidCallback? onTap,
  }) {
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final subColor = isPending
        ? (isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8))
        : (isWarning
            ? const Color(0xFFF59E0B)
            : (isPassed
                ? (isDark ? AppTheme.textSecondary : const Color(0xFF64748B))
                : AppTheme.dangerRed));
    final iconColor = isPending
        ? (isDark ? const Color(0xFF475569) : const Color(0xFF94A3B8))
        : (isWarning
            ? const Color(0xFFF59E0B)
            : (isPassed
                ? (isDark ? Colors.white70 : const Color(0xFF475569))
                : AppTheme.dangerRed));

    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: titleColor, fontSize: 12, fontWeight: FontWeight.w600)),
                Text(subtitle, style: TextStyle(color: subColor, fontSize: 11)),
              ],
            ),
          ),
          if (isLoading)
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primaryBlue),
            )
          else if (isPending)
            Icon(
              Icons.hourglass_empty_rounded,
              size: 15,
              color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
            )
          else if (isWarning)
            const Icon(Icons.warning_amber_rounded, color: Color(0xFFF59E0B), size: 18)
          else if (isPassed)
            const Icon(Icons.check_circle_rounded, color: AppTheme.accentGreen, size: 18)
          else
            const Icon(Icons.cancel_rounded, color: AppTheme.dangerRed, size: 18),
        ],
      ),
    );

    if (onTap != null) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: content,
      );
    }

    return content;
  }

  /**
   * Main entry point when student clicks on an exam card.
   */
  Future<void> _enterExam(Map<String, dynamic> exam) async {
    if (exam['is_locked'] == true) {
      Navigator.of(context).pushNamed(
        AppRoutes.lockout,
        arguments: {
          'exam_id': exam['id'],
          'exam_title': exam['title'],
          'lock_reason': exam['lock_reason'],
        },
      );
      return;
    }

    final bool requiresToken = (exam['requires_token'] == true) ||
        (exam['token'] != null &&
            exam['token'].toString().trim().isNotEmpty &&
            exam['token_mode'] != 'none') ||
        exam['token_mode'] == 'rotating_5m';

    if (exam['is_available'] != true || (!requiresToken && exam['url'] == null)) {
      AppNotification.showWarning(
        context,
        tr('Ujian Belum Tersedia', 'Exam Not Yet Available'),
        subtitle: tr(
          'Ujian belum dapat dimulai sesuai jadwal yang ditetapkan.',
          'The exam cannot be started yet according to the set schedule.',
        ),
      );
      return;
    }

    // Trigger pre-flight diagnostic inspection
    await _showPreFlightDiagnosticsModal(exam);
  }

  Future<void> _processExamLaunch(Map<String, dynamic> exam) async {
    final pendingUpdate = AppUpdateService.instance.latestUpdateInfo ??
        await AppUpdateService.instance.checkForUpdate();
    if (!mounted) return;
    if (pendingUpdate != null && AppUpdateService.instance.isForceUpdateRequired(pendingUpdate)) {
      AppUpdateDialog.show(context, pendingUpdate);
      return;
    }

    final rawToken = exam['token'];
    final tokenMode = exam['token_mode'];
    final bool requiresToken = (exam['requires_token'] == true) ||
        (rawToken != null &&
            rawToken.toString().trim().isNotEmpty &&
            tokenMode != 'none');

    if (!requiresToken) {
      _launchExam(exam);
    } else {
      _showTokenModal(exam);
    }
  }

  void _launchExam(Map<String, dynamic> exam) {
    final examId = exam['id'];
    if (examId is int) {
      ExamReminderService.cancelExamReminders(examId);
    }
    Navigator.of(context).pushNamed(
      AppRoutes.examPlayer,
      arguments: exam,
    ).then((_) {
      _controller.loadExams();
      _controller.loadHistory();
    });
  }

  void _showTokenModal(Map<String, dynamic> exam) {
    final tokenController = TextEditingController();
    String? tokenError;
    bool isVerifying = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final isDark = AppTheme.isDark(context);
            final dialogBg = isDark ? AppTheme.surfaceDark : Colors.white;
            final dialogBorder = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
            final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
            final descColor = isDark ? AppTheme.textSecondary : const Color(0xFF475569);
            final inputFill = isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9);
            final inputBorder = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
            final inputTextColor = isDark ? Colors.white : const Color(0xFF0F172A);

            return RepaintBoundary(
              child: AlertDialog(
                backgroundColor: dialogBg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: dialogBorder),
                ),
                title: Row(
                  children: [
                    const Icon(Icons.vpn_key_rounded, color: AppTheme.accentYellow, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        tr('Masukkan Token Ujian', 'Enter Exam Token'),
                        style: TextStyle(color: titleColor, fontSize: 16, fontWeight: FontWeight.bold),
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
                        'Ujian "${exam['title']}" memerlukan 6 karakter token yang dibagikan oleh pengawas ruangan.',
                        'Exam "${exam['title']}" requires a 6-character token provided by the room proctor.',
                      ),
                      style: TextStyle(color: descColor, fontSize: 12, height: 1.4),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: tokenController,
                      autofocus: true,
                      enabled: !isVerifying,
                      textAlign: TextAlign.center,
                      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                      textCapitalization: TextCapitalization.characters,
                      maxLength: 6,
                      style: TextStyle(
                        color: inputTextColor,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 6,
                      ),
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: '••••••',
                        hintStyle: TextStyle(
                          color: isDark ? Colors.white.withOpacity(0.2) : const Color(0xFF94A3B8),
                          letterSpacing: 6,
                        ),
                        filled: true,
                        fillColor: inputFill,
                        errorText: tokenError,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: inputBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: AppTheme.primaryShiei, width: 2),
                        ),
                      ),
                      onChanged: (_) {
                        if (tokenError != null) {
                          setModalState(() => tokenError = null);
                        }
                      },
                      onSubmitted: (val) {
                        if (isVerifying) return;
                        _validateAndSubmitToken(
                          val,
                          exam,
                          ctx,
                          setModalState,
                          (loading) => isVerifying = loading,
                          (err) => tokenError = err,
                        );
                      },
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: isVerifying ? null : () => Navigator.pop(ctx),
                    child: Text(
                      tr('Batal', 'Cancel'),
                      style: TextStyle(color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B)),
                    ),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryShiei,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    ),
                    onPressed: isVerifying
                        ? null
                        : () {
                            _validateAndSubmitToken(
                              tokenController.text,
                              exam,
                              ctx,
                              setModalState,
                              (loading) => isVerifying = loading,
                              (err) => tokenError = err,
                            );
                          },
                    child: isVerifying
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Text(tr('Mulai Ujian', 'Start Exam')),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _validateAndSubmitToken(
    String input,
    Map<String, dynamic> exam,
    BuildContext dialogContext,
    void Function(void Function()) setModalState,
    void Function(bool) setLoading,
    void Function(String?) setError,
  ) async {
    final sanitizedInput = input.trim().toUpperCase();

    if (sanitizedInput.isEmpty) {
      setModalState(() {
        setError(tr('Token tidak boleh kosong.', 'Token cannot be empty.'));
      });
      return;
    }

    final rawExamId = exam['id'];
    final examId = rawExamId is int ? rawExamId : int.tryParse(rawExamId?.toString() ?? '');
    if (examId == null) {
      setModalState(() {
        setError(tr('ID ujian tidak valid.', 'Invalid exam ID.'));
      });
      return;
    }

    setModalState(() {
      setLoading(true);
      setError(null);
    });

    try {
      final res = await _api.post(
        ApiEndpoints.verifyExamToken(examId),
        data: {'token': sanitizedInput},
      );
      final body = res.data;
      if (body is Map && body['status'] == 'success') {
        final verifiedExam = Map<String, dynamic>.from(exam);
        if (body['data'] is Map) {
          (body['data'] as Map).forEach((k, v) {
            if (v != null) verifiedExam[k.toString()] = v;
          });
        }
        if (dialogContext.mounted) {
          Navigator.pop(dialogContext);
        }
        if (mounted) {
          _launchExam(verifiedExam);
        }
        return;
      }

      final msg = (body is Map ? body['message']?.toString() : null) ??
          tr('Token ujian salah atau sudah kadaluarsa!', 'Exam token is invalid or expired!');
      if (dialogContext.mounted) {
        setModalState(() {
          setLoading(false);
          setError(msg);
        });
      }
    } on DioException catch (e) {
      final data = e.response?.data;
      final serverMsg = (data is Map ? data['message']?.toString() : null) ??
          tr(
            'Gagal memverifikasi token ke server. Periksa koneksi Anda.',
            'Failed to verify token with server. Check your connection.',
          );
      if (dialogContext.mounted) {
        setModalState(() {
          setLoading(false);
          setError(serverMsg);
        });
      }
    } catch (_) {
      if (dialogContext.mounted) {
        setModalState(() {
          setLoading(false);
          setError(tr('Gagal memverifikasi token ujian.', 'Failed to verify exam token.'));
        });
      }
    }
  }

  void _confirmLogout() {
    final isDark = AppTheme.isDark(context);
    final dialogBg = isDark ? AppTheme.surfaceDark : Colors.white;
    final dialogBorder = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final contentColor = isDark ? AppTheme.textSecondary : const Color(0xFF475569);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: dialogBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: dialogBorder),
        ),
        title: Text(
          tr('Konfirmasi Keluar Akun', 'Confirm Sign Out'),
          style: TextStyle(color: titleColor, fontWeight: FontWeight.bold),
        ),
        content: Text(
          tr(
            'Keluar dari akun ujian? Anda harus masuk kembali menggunakan NISN/Nama Pengguna dan kata sandi.',
            'Sign out of your exam account? You will need to sign in again using your NISN/Username and password.',
          ),
          style: TextStyle(color: contentColor, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              tr('Batal', 'Cancel'),
              style: TextStyle(color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B)),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.dangerRed,
              foregroundColor: Colors.white,
              minimumSize: const Size(80, 36),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              await _controller.logout();
              if (mounted) {
                Navigator.of(context).pushReplacementNamed(AppRoutes.login);
              }
            },
            child: Text(tr('Keluar', 'Sign Out')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final user = _controller.currentUser;

        String getAppBarTitle() {
          switch (_currentTabIndex) {
            case 1:
              return tr('Riwayat Ujian Siswa', 'Student Exam History');
            case 2:
              return tr('Profil Siswa', 'Student Profile');
            case 0:
            default:
              return tr('Jadwal Ujian Siswa', 'Student Exam Schedule');
          }
        }

        List<Widget> getAppBarActions() {
          switch (_currentTabIndex) {
            case 1:
              return [
                IconButton(
                  icon: const Icon(Icons.refresh_rounded),
                  tooltip: tr('Muat Ulang Riwayat', 'Reload History'),
                  onPressed: () => _controller.loadHistory(isManualRefresh: true),
                ),
              ];
            case 2:
              return [
                IconButton(
                  icon: const Icon(Icons.refresh_rounded),
                  tooltip: tr('Muat Ulang Profil', 'Reload Profile'),
                  onPressed: () => _controller.refreshProfile(isManualRefresh: true),
                ),
                IconButton(
                  icon: const Icon(Icons.settings_outlined),
                  tooltip: tr('Pengaturan Kiosk', 'Kiosk Settings'),
                  onPressed: () => Navigator.of(context).pushNamed(AppRoutes.settings),
                ),
                IconButton(
                  icon: const Icon(Icons.logout_rounded, color: AppTheme.dangerRed),
                  tooltip: tr('Keluar Akun', 'Sign Out'),
                  onPressed: _confirmLogout,
                ),
              ];
            case 0:
            default:
              return [
                IconButton(
                  icon: const Icon(Icons.refresh_rounded),
                  tooltip: tr('Muat Ulang Daftar Ujian', 'Reload Exam List'),
                  onPressed: () {
                    _controller.loadExams(clearPrevious: true);
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.settings_outlined),
                  tooltip: tr('Pengaturan Kiosk', 'Kiosk Settings'),
                  onPressed: () => Navigator.of(context).pushNamed(AppRoutes.settings),
                ),
              ];
          }
        }

        final isDark = AppTheme.isDark(context);

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            // Check if any modal sheet/dialog is open
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
              return;
            }
            // Bottom navigation bar root (Any tab: Ujian, Riwayat, Profil)
            await AppExitDialog.show(context);
          },
          child: Scaffold(
            backgroundColor: AppTheme.background(context),
            appBar: AppBar(
              title: _currentTabIndex == 0
                  ? const ShieiBrandLogo(logoSize: 26, fontSize: 17)
                  : Text(getAppBarTitle()),
              actions: getAppBarActions(),
            ),
            body: IndexedStack(
              index: _currentTabIndex,
              children: [
                _buildExamsTab(user),
                _buildHistoryTab(),
                _buildProfileTab(user),
              ],
            ),
            bottomNavigationBar: FluidCurvedBottomBar(
              currentIndex: _currentTabIndex,
              backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
              activeColor: AppTheme.primaryGlow,
              inactiveColor: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
              borderColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
              items: [
                FluidNavItem(
                  icon: Icons.assignment_rounded,
                  activeIcon: Icons.assignment_rounded,
                  label: tr('Ujian', 'Exams'),
                ),
                FluidNavItem(
                  icon: Icons.history_edu_rounded,
                  activeIcon: Icons.history_edu_rounded,
                  label: tr('Riwayat', 'History'),
                ),
                FluidNavItem(
                  icon: Icons.person_rounded,
                  activeIcon: Icons.person_rounded,
                  label: tr('Profil', 'Profile'),
                ),
              ],
              onTap: (index) {
                FocusManager.instance.primaryFocus?.unfocus();
                setState(() {
                  _currentTabIndex = index;
                });
                if (index == 1 && !_controller.hasLoadedHistory) {
                  _controller.loadHistory(isManualRefresh: false);
                } else if (index == 2 && _controller.currentUser == null) {
                  _controller.refreshProfile(isManualRefresh: false);
                }
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildExamsTab(Map<String, dynamic>? user) {
    final isDark = AppTheme.isDark(context);
    final now = DateTime.now();
    final oneWeekLater = now.add(const Duration(days: 7));

    // 1. Identify all exams already completed/submitted in student history
    final completedExamIds = _controller.history
        .where((h) {
          final st = (h['status'] ?? '').toString().toLowerCase();
          return st == 'completed' || st == 'submitted';
        })
        .map((h) => h['link_id'] ?? h['link']?['id'] ?? h['id'])
        .whereType<int>()
        .toSet();

    // 2. Exclude finished & ended exams from active exam schedule,
    //    and strictly limit to exams scheduled within 1 week (now to now + 7 days)
    final activeExams = _controller.exams.where((exam) {
      // 2a. Exclude completed/submitted exams
      final progressStatus = (exam['progress']?['status'] ?? '').toString().toLowerCase();
      if (progressStatus == 'completed' || progressStatus == 'submitted') return false;
      final examId = exam['id'];
      if (examId is int && completedExamIds.contains(examId)) return false;

      // 2b. Exclude expired / ended exams (status sudah berakhir -> pindah ke riwayat)
      if (exam['is_expired'] == true) return false;
      final rawEnd = exam['end_time'];
      if (rawEnd != null) {
        final endDt = DateTime.tryParse(rawEnd.toString())?.toLocal();
        if (endDt != null && now.isAfter(endDt)) {
          return false;
        }
      }

      // 2c. Only show if within 1 week (hanya show kalo dalam seminggu aja)
      final rawStart = exam['start_time'];
      if (rawStart != null) {
        final startDt = DateTime.tryParse(rawStart.toString())?.toLocal();
        if (startDt != null && startDt.isAfter(oneWeekLater)) {
          return false; // Jadwal lebih dari 7 hari ke depan
        }
      }

      return true;
    }).toList();

    // 3. Apply live search filter across title, subject, class, and teacher
    final filteredExams = activeExams.where((exam) {
      if (_examSearchQuery.isEmpty) return true;
      final title = (exam['title'] ?? '').toString().toLowerCase();
      final subject = (exam['subject'] ?? '').toString().toLowerCase();
      final className = (exam['class_major']?['name'] ?? '').toString().toLowerCase();
      final teacher = (exam['teacher_name'] ?? '').toString().toLowerCase();
      return title.contains(_examSearchQuery) ||
          subject.contains(_examSearchQuery) ||
          className.contains(_examSearchQuery) ||
          teacher.contains(_examSearchQuery);
    }).toList();

    return RefreshIndicator(
      onRefresh: () => _controller.loadExams(clearPrevious: true),
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          // Student Profile Summary Banner (Targeted by Tour Step 0)
          Container(
            key: _tourKeys.studentCardKey,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              gradient: isDark
                  ? const LinearGradient(
                      colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : const LinearGradient(
                      colors: [Colors.white, Color(0xFFF1F5F9)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark ? AppTheme.primaryShiei.withOpacity(0.35) : AppTheme.primaryShiei.withOpacity(0.25),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: isDark ? AppTheme.primaryShiei.withOpacity(0.08) : Colors.black.withOpacity(0.04),
                  blurRadius: 18,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: _controller.isLoading
                ? const ShieiShimmer(
                    child: Row(
                      children: [
                        ShieiSkeletonCircle(size: 44),
                        SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  ShieiSkeletonBox(width: 130, height: 16, borderRadius: 4),
                                  ShieiSkeletonBox(width: 48, height: 18, borderRadius: 6),
                                ],
                              ),
                              SizedBox(height: 6),
                              ShieiSkeletonBox(width: 90, height: 16, borderRadius: 6),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                : Row(
                    children: [
                      // Styled Student Avatar with Gradient Ring
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            colors: [Color(0xFFF97316), Color(0xFFEA580C)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppTheme.primaryShiei.withOpacity(0.3),
                              blurRadius: 10,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(2.0),
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isDark ? const Color(0xFF0F172A) : Colors.white,
                            ),
                            child: const Icon(
                              Icons.school_rounded,
                              color: AppTheme.primaryGlow,
                              size: 22,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Text(
                                    user?['name'] ?? tr('Siswa Ujian', 'Exam Student'),
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                                      letterSpacing: 0.2,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryShiei.withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: AppTheme.primaryShiei.withOpacity(0.3)),
                                  ),
                                  child: Text(
                                    '${user?['class_name'] ?? user?['class_major']?['name'] ?? '-'}',
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: AppTheme.primaryGlow,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF0B1120) : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                                ),
                              ),
                              child: Text(
                                'NISN: ${user?['nisn'] ?? '-'}',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 14),

          // Live Search Bar for Exams (Targeted by Tour Step 1)
          Container(
            key: _tourKeys.examSearchKey,
            decoration: BoxDecoration(
              color: isDark ? AppTheme.surfaceDark : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _examSearchQuery.isNotEmpty
                    ? AppTheme.primaryGlow.withOpacity(0.6)
                    : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                width: _examSearchQuery.isNotEmpty ? 1.5 : 1,
              ),
              boxShadow: [
                if (!isDark)
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
              ],
            ),
            child: TextField(
              controller: _examSearchController,
              textInputAction: TextInputAction.search,
              onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
              onSubmitted: (_) => FocusScope.of(context).unfocus(),
              style: TextStyle(
                color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                fontSize: 13,
              ),
              decoration: InputDecoration(
                hintText: tr('Cari ujian atau mata pelajaran...', 'Search exams or subjects...'),
                hintStyle: TextStyle(
                  color: isDark ? AppTheme.textMuted : AppTheme.textMutedLight,
                  fontSize: 13,
                ),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                  size: 20,
                ),
                suffixIcon: _examSearchQuery.isNotEmpty
                    ? IconButton(
                        icon: Icon(
                          Icons.clear_rounded,
                          color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                          size: 18,
                        ),
                        onPressed: () {
                          _examSearchController.clear();
                          setState(() => _examSearchQuery = '');
                        },
                      )
                    : null,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
              onChanged: (val) {
                setState(() => _examSearchQuery = val.trim().toLowerCase());
              },
            ),
          ),
          const SizedBox(height: 16),

          Row(
            key: _tourKeys.examSectionKey,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Text(
                    tr('Daftar Ujian Terjadwal', 'Scheduled Exams'),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryShiei.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: AppTheme.primaryShiei.withOpacity(0.3)),
                    ),
                    child: Text(
                      tr('7 Hari', '7 Days'),
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.primaryGlow,
                      ),
                    ),
                  ),
                ],
              ),
              if (_examSearchQuery.isNotEmpty)
                Text(
                  '${filteredExams.length} ${tr('ditemukan', 'found')}',
                  style: const TextStyle(fontSize: 11, color: AppTheme.primaryGlow, fontWeight: FontWeight.bold),
                ),
            ],
          ),
          const SizedBox(height: 12),

          if (_controller.isLoading)
            const StudentExamCardSkeleton(count: 3, padding: EdgeInsets.zero)
          else if (_controller.errorMessage != null && _controller.exams.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32.0),
                child: Column(
                  children: [
                    const Icon(Icons.cloud_off_rounded, size: 48, color: AppTheme.textSecondary),
                    const SizedBox(height: 12),
                    Text(
                      _controller.errorMessage!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppTheme.textSecondary),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(minimumSize: const Size(120, 38)),
                      onPressed: () => _controller.loadExams(clearPrevious: true),
                      child: Text(tr('Coba Lagi', 'Retry')),
                    ),
                  ],
                ),
              ),
            )
          else if (activeExams.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32.0),
                child: Column(
                  children: [
                    Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            AppTheme.primaryShiei.withValues(alpha: isDark ? 0.22 : 0.14),
                            AppTheme.accentGreen.withValues(alpha: isDark ? 0.16 : 0.10),
                          ],
                        ),
                        border: Border.all(
                          color: AppTheme.primaryShiei.withValues(alpha: isDark ? 0.38 : 0.25),
                          width: 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.primaryShiei.withValues(alpha: isDark ? 0.18 : 0.08),
                            blurRadius: 18,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.event_available_rounded,
                        size: 32,
                        color: AppTheme.primaryGlow,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      tr('Semua Ujian Telah Selesai', 'All Exams Completed'),
                      style: TextStyle(
                        color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        'Tidak ada jadwal ujian aktif dalam 7 hari ke depan. Anda dapat memeriksa riwayat dan hasil ujian di tab "Riwayat".',
                        'No active exams scheduled in the next 7 days. You can view past exams and results in the "History" tab.',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (filteredExams.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32.0),
                child: Column(
                  children: [
                    const Icon(Icons.search_off_rounded, size: 44, color: AppTheme.textSecondary),
                    const SizedBox(height: 12),
                    Text(
                      tr('Tidak Ditemukan Hasil', 'No Results Found'),
                      style: TextStyle(
                        color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        'Tidak ada ujian yang cocok dengan kata kunci "$_examSearchQuery".',
                        'No exams matched "$_examSearchQuery".',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            ...filteredExams.map((exam) => _buildExamCard(exam)).toList(),
        ],
      ),
    );
  }

  void _showHistoryDetailModal(Map<String, dynamic> item) {
    final link = item['link'] ?? {};
    final rawStatus = (item['status'] ?? 'completed').toString().toLowerCase();
    final isLocked = item['is_locked'] == true || rawStatus == 'locked' || rawStatus == 'terminated' || rawStatus == 'exited';
    final isCompleted = rawStatus == 'completed' || rawStatus == 'submitted';
    final isEnded = rawStatus == 'ended' || rawStatus == 'expired' || item['is_expired'] == true;
    final isInProgress = !isLocked && !isCompleted && !isEnded;

    final score = item['score'];
    final title = link['title'] ?? tr('Ujian Digital', 'Digital Exam');
    final subject = localizeSubject(link['subject']?.toString());
    final duration = link['duration_minutes'] ?? 60;
    final startTime = item['start_time'] ?? item['created_at'];
    final endTime = item['end_time'] ?? item['updated_at'];

    // Calculate actual elapsed student duration
    int elapsedSec = 0;
    if (item['elapsed_seconds'] is int) {
      elapsedSec = item['elapsed_seconds'] as int;
    } else if (item['elapsed_seconds'] is num) {
      elapsedSec = (item['elapsed_seconds'] as num).toInt();
    } else if (startTime != null) {
      try {
        final startDt = DateTime.parse(startTime.toString()).toLocal();
        final endDt = (isCompleted && endTime != null)
            ? DateTime.parse(endTime.toString()).toLocal()
            : DateTime.now();
        elapsedSec = endDt.difference(startDt).inSeconds;
        if (elapsedSec < 0) elapsedSec = 0;
      } catch (_) {}
    }

    String formatDurationSpent(int seconds) {
      if (isEnded && seconds <= 0) return tr('Tidak Dikerjakan (Waktu Berakhir)', 'Not Attempted (Time Expired)');
      if (seconds <= 0) return tr('Baru dimulai (< 1 menit)', 'Just started (< 1 min)');
      final hours = seconds ~/ 3600;
      final minutes = (seconds % 3600) ~/ 60;
      final remainingSeconds = seconds % 60;

      if (hours > 0) {
        return tr(
          '$hours Jam $minutes Menit $remainingSeconds Detik',
          '${hours}h ${minutes}m ${remainingSeconds}s',
        );
      } else if (minutes > 0) {
        return tr(
          '$minutes Menit $remainingSeconds Detik',
          '${minutes}m ${remainingSeconds}s',
        );
      } else {
        return tr('$remainingSeconds Detik', '${remainingSeconds}s');
      }
    }

    // Violation & integrity tracking
    final violationsCount = (item['violations_count'] as num?)?.toInt() ?? 0;
    final List<dynamic> violationLogs = (item['violation_logs'] as List?) ?? const [];
    final unlockedByName = item['unlocked_by_name']?.toString();
    final List<String> unlockedByNames = ((item['unlocked_by_names'] as List?) ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList();
    final String? unlockersSummary = unlockedByNames.isNotEmpty
        ? unlockedByNames.join(', ')
        : (unlockedByName != null && unlockedByName.isNotEmpty ? unlockedByName : null);
    final lockReason = item['lock_reason']?.toString();
    final bool wasUnlocked = item['was_unlocked'] == true;
    final bool effectiveLocked = isLocked || (violationsCount > 0 && !isCompleted && !wasUnlocked);

    IconData formatViolationIcon(String? eventType) {
      switch (eventType) {
        case 'app_minimize':
        case 'app_switch':
        case 'tab_switch':
          return Icons.exit_to_app_rounded;
        case 'overlay_detected':
        case 'notification_pulldown':
          return Icons.layers_rounded;
        case 'split_screen':
          return Icons.splitscreen_rounded;
        case 'screenshot_attempt':
          return Icons.screenshot_monitor_rounded;
        case 'external_display':
          return Icons.cast_connected_rounded;
        case 'bluetooth_enabled':
          return Icons.bluetooth_connected_rounded;
        case 'proctor_kick':
          return Icons.gavel_rounded;
        default:
          return Icons.warning_amber_rounded;
      }
    }

    String formatViolationLabel(String? eventType) {
      switch (eventType) {
        case 'app_minimize':
          return tr('Keluar / Minimize Aplikasi', 'Left / Minimized App');
        case 'overlay_detected':
          return tr('Overlay / Notifikasi Mengambang', 'Overlay / Floating Notification');
        case 'split_screen':
          return tr('Layar Belah (Split Screen)', 'Split Screen');
        case 'screenshot_attempt':
          return tr('Percobaan Tangkapan Layar', 'Screenshot Attempt');
        case 'external_display':
          return tr('Layar Eksternal / Mirroring', 'External Display / Mirroring');
        case 'bluetooth_enabled':
          return tr('Bluetooth Aktif', 'Bluetooth Enabled');
        case 'usb_debugging':
          return tr('USB Debugging Aktif', 'USB Debugging Active');
        case 'proctor_kick':
          return tr('Dikeluarkan oleh Pengawas', 'Removed by Proctor');
        default:
          return (eventType ?? tr('Pelanggaran', 'Violation')).replaceAll('_', ' ').toUpperCase();
      }
    }

    String integrityText;
    Color integrityColor;

    if (effectiveLocked) {
      integrityText = violationsCount > 0
          ? tr(
              '$violationsCount Pelanggaran Terdeteksi\n(Sesi Terkunci)',
              '$violationsCount Violation(s) Detected\n(Session Locked)',
            )
          : tr(
              'Sesi Terkunci /\nDihentikan Pengawas',
              'Session Locked /\nTerminated by Proctor',
            );
      integrityColor = AppTheme.dangerRed;
    } else if (violationsCount > 0) {
      integrityText = tr(
        '$violationsCount Pelanggaran\n(Telah Dibuka Pengawas${unlockersSummary != null ? ': $unlockersSummary' : ''})',
        '$violationsCount Violation(s)\n(Unlocked by Proctor${unlockersSummary != null ? ': $unlockersSummary' : ''})',
      );
      integrityColor = const Color(0xFFF59E0B);
    } else if (isEnded && elapsedSec <= 0) {
      integrityText = tr(
        'Tidak Mengerjakan\n(Waktu Ujian Berakhir)',
        'Not Attempted\n(Exam Time Ended)',
      );
      integrityColor = const Color(0xFF94A3B8);
    } else {
      integrityText = tr(
        'Tertib / Bersih\n(0 Pelanggaran)',
        'Clean / Compliant\n(0 Violations)',
      );
      integrityColor = AppTheme.accentGreen;
    }

    String formatDate(dynamic dateStr) {
      if (dateStr == null) return '-';
      try {
        final dt = DateTime.parse(dateStr.toString()).toLocal();
        return DateFormat('d MMMM yyyy, HH:mm', LocaleController.instance.intlLocale).format(dt);
      } catch (_) {
        return dateStr.toString();
      }
    }

    final bool hasWarningTab = violationsCount > 0 ||
        violationLogs.isNotEmpty ||
        (effectiveLocked && lockReason != null && lockReason.isNotEmpty);
    int activeDetailTab = 0;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 600),
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final isDark = AppTheme.isDark(ctx);
        final Color bannerColor = isDark
            ? (effectiveLocked
                ? AppTheme.dangerRed
                : (isCompleted
                    ? AppTheme.accentGreen
                    : (isEnded ? const Color(0xFF94A3B8) : AppTheme.primaryBlue)))
            : (effectiveLocked
                ? const Color(0xFFDC2626)
                : (isCompleted
                    ? const Color(0xFF16A34A)
                    : (isEnded ? const Color(0xFF64748B) : const Color(0xFF2563EB))));

        final List<Color> bannerGradient = isDark
            ? (effectiveLocked
                ? [const Color(0xFF2A0A0A), const Color(0xFF140707)]
                : (isCompleted
                    ? [const Color(0xFF06281D), const Color(0xFF091F18)]
                    : (isEnded
                        ? [const Color(0xFF1E293B), const Color(0xFF0F172A)]
                        : [const Color(0xFF0C2440), const Color(0xFF08182B)])))
            : (effectiveLocked
                ? [const Color(0xFFFEF2F2), const Color(0xFFFEE2E2)]
                : (isCompleted
                    ? [const Color(0xFFF0FDF4), const Color(0xFFDCFCE7)]
                    : (isEnded
                        ? [const Color(0xFFF1F5F9), const Color(0xFFE2E8F0)]
                        : [const Color(0xFFEFF6FF), const Color(0xFFDBEAFE)])));

        final String bannerStatusTitle = effectiveLocked
            ? tr('STATUS: TERKUNCI / DIHENTIKAN', 'STATUS: LOCKED / TERMINATED')
            : (isCompleted
                ? tr('STATUS: SELESAI & TERVERIFIKASI', 'STATUS: COMPLETED & VERIFIED')
                : (isEnded
                    ? tr('STATUS: UJIAN TELAH BERAKHIR', 'STATUS: EXAM ENDED')
                    : tr('STATUS: SEDANG DIKERJAKAN', 'STATUS: IN PROGRESS')));

        final String bannerSubtitle = effectiveLocked
            ? tr('Sesi dihentikan karena pelanggaran / pengawas', 'Session stopped due to violation / proctor action')
            : (isCompleted
                ? (score != null
                    ? '${tr('Nilai', 'Score')}: $score / 100'
                    : tr('Jawaban tersimpan otomatis', 'Answers saved automatically'))
                : (isEnded
                    ? tr('Batas waktu pengerjaan ujian telah selesai', 'Exam time window has ended')
                    : tr('Sesi pengerjaan aktif sedang berlangsung', 'Active exam session in progress')));

        final IconData bannerIcon = isLocked
            ? Icons.lock_rounded
            : (isCompleted
                ? (score != null ? Icons.military_tech_rounded : Icons.task_alt_rounded)
                : (isEnded ? Icons.event_busy_rounded : Icons.timelapse_rounded));

        return Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(
              top: BorderSide(
                color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                width: 1.5,
              ),
            ),
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryShiei.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              subject.toUpperCase(),
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.primaryGlow,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Status & Score Banner (3-Tier dynamic)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: bannerGradient),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: bannerColor.withOpacity(0.5)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: bannerColor.withOpacity(0.2),
                        ),
                        child: Icon(bannerIcon, color: bannerColor, size: 26),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              bannerStatusTitle,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: bannerColor,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              bannerSubtitle,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: isDark
                                    ? Colors.white
                                    : (isLocked
                                        ? const Color(0xFF991B1B)
                                        : (isEnded
                                            ? const Color(0xFF475569)
                                            : (isInProgress
                                                ? const Color(0xFF1E40AF)
                                                : const Color(0xFF166534)))),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                Container(
                  height: 42,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final tabCount = hasWarningTab ? 2 : 1;
                      final tabWidth = constraints.maxWidth / tabCount;
                      return Stack(
                        children: [
                          AnimatedPositioned(
                            duration: const Duration(milliseconds: 240),
                            curve: Curves.easeOutCubic,
                            left: (!hasWarningTab || activeDetailTab == 0) ? 0 : tabWidth,
                            top: 0,
                            bottom: 0,
                            width: tabWidth,
                            child: Container(
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF0F172A) : Colors.white,
                                borderRadius: BorderRadius.circular(9),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(isDark ? 0.25 : 0.06),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => setSheetState(() => activeDetailTab = 0),
                                  child: Center(
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.info_outline_rounded,
                                          size: 15,
                                          color: (!hasWarningTab || activeDetailTab == 0)
                                              ? AppTheme.primaryGlow
                                              : (isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight),
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            tr('Info Ujian', 'Exam Info'),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: (!hasWarningTab || activeDetailTab == 0)
                                                  ? (isDark ? Colors.white : AppTheme.textPrimaryLight)
                                                  : (isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (hasWarningTab)
                                Expanded(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => setSheetState(() => activeDetailTab = 1),
                                    child: Center(
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.warning_amber_rounded,
                                            size: 15,
                                            color: activeDetailTab == 1
                                                ? (effectiveLocked ? AppTheme.dangerRed : const Color(0xFFD97706))
                                                : (isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight),
                                          ),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              violationsCount > 0
                                                  ? '${tr('Pelanggaran', 'Violations')} ($violationsCount)'
                                                  : tr('Pelanggaran', 'Violations'),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                                color: activeDetailTab == 1
                                                    ? (effectiveLocked ? AppTheme.dangerRed : const Color(0xFFD97706))
                                                    : (isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),

                AnimatedSize(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) {
                      final isWarningPane = child.key == const ValueKey('tab_warning');
                      final beginOffset = isWarningPane
                          ? const Offset(0.18, 0)
                          : const Offset(-0.18, 0);
                      return SlideTransition(
                        position: Tween<Offset>(begin: beginOffset, end: Offset.zero).animate(animation),
                        child: FadeTransition(opacity: animation, child: child),
                      );
                    },
                    child: (!hasWarningTab || activeDetailTab == 0)
                        ? Container(
                            key: const ValueKey('tab_info'),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: isDark ? AppTheme.surfaceDark : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Column(
                              children: [
                                _buildHistoryDetailRow(ctx, tr('Lama Pengerjaan:', 'Time Spent:'), formatDurationSpent(elapsedSec), valueColor: AppTheme.primaryGlow),
                                Divider(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0), height: 16),
                                _buildHistoryDetailRow(ctx, tr('Batas Alokasi Waktu:', 'Allocated Time:'), FormatUtils.formatDurationHoursMinutes(duration)),
                                Divider(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0), height: 16),
                                _buildHistoryDetailRow(
                                  ctx,
                                  (isEnded && elapsedSec <= 0)
                                      ? tr('Jadwal Mulai:', 'Scheduled Start:')
                                      : tr('Waktu Mulai:', 'Start Time:'),
                                  formatDate(startTime),
                                ),
                                Divider(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0), height: 16),
                                _buildHistoryDetailRow(
                                  ctx,
                                  isCompleted
                                      ? tr('Waktu Selesai:', 'Completed At:')
                                      : (isEnded
                                          ? tr('Waktu Berakhir:', 'Ended At:')
                                          : tr('Aktivitas Terakhir:', 'Last Activity:')),
                                  formatDate(endTime),
                                ),
                                Divider(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0), height: 16),
                                _buildHistoryDetailRow(
                                  ctx,
                                  tr('Riwayat Integritas:', 'Integrity Record:'),
                                  integrityText,
                                  valueColor: integrityColor,
                                ),
                              ],
                            ),
                          )
                        : Column(
                            key: const ValueKey('tab_warning'),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (effectiveLocked && lockReason != null && lockReason.isNotEmpty)
                                Container(
                                  width: double.infinity,
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: isDark ? const Color(0xFF2A0A0A) : const Color(0xFFFEF2F2),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: AppTheme.dangerRed.withOpacity(0.35),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.lock_outline_rounded,
                                        size: 16,
                                        color: AppTheme.dangerRed,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${tr('Status Terkunci', 'Locked Reason')}: $lockReason',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: AppTheme.dangerRed,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (violationLogs.isNotEmpty)
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxHeight: (MediaQuery.of(ctx).size.height * 0.44).clamp(240.0, 420.0),
                                  ),
                                  child: Scrollbar(
                                    thumbVisibility: violationLogs.length > 2,
                                    radius: const Radius.circular(8),
                                    child: ListView.separated(
                                      shrinkWrap: true,
                                      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                                      padding: EdgeInsets.only(right: violationLogs.length > 2 ? 6 : 0),
                                      itemCount: violationLogs.length,
                                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                                      itemBuilder: (_, idx) {
                                        final rawLog = violationLogs[idx];
                                        final log = rawLog is Map ? Map<String, dynamic>.from(rawLog) : <String, dynamic>{};
                                        final eventType = log['event_type']?.toString();
                                        final eventLabel = formatViolationLabel(eventType);
                                        final rawDetails = log['details']?.toString();
                      final details = localizeViolationDetail(rawDetails);
                                        final occurredAt = formatDate(log['occurred_at']);
                                        final rawLogUnlocker = log['unlocked_by_name']?.toString();
                                        final logUnlocker = (rawLogUnlocker != null && rawLogUnlocker.isNotEmpty)
                                            ? rawLogUnlocker
                                            : ((!effectiveLocked && violationLogs.length == 1 && unlockedByName != null && unlockedByName.isNotEmpty)
                                                ? unlockedByName
                                                : null);
                                        final logUnlockedAt = log['unlocked_at'] != null ? formatDate(log['unlocked_at']) : null;

                                        return Container(
                                          padding: const EdgeInsets.all(12),
                                          decoration: BoxDecoration(
                                            color: isDark ? AppTheme.surfaceDark : const Color(0xFFF8FAFC),
                                            borderRadius: BorderRadius.circular(12),
                                            border: Border.all(
                                              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                            ),
                                          ),
                                          child: Row(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Container(
                                                width: 34,
                                                height: 34,
                                                decoration: BoxDecoration(
                                                  color: AppTheme.dangerRed.withOpacity(0.12),
                                                  borderRadius: BorderRadius.circular(10),
                                                ),
                                                child: Icon(
                                                  formatViolationIcon(eventType),
                                                  size: 18,
                                                  color: AppTheme.dangerRed,
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      eventLabel,
                                                      style: TextStyle(
                                                        fontSize: 12.5,
                                                        fontWeight: FontWeight.bold,
                                                        color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      occurredAt,
                                                      style: TextStyle(
                                                        fontSize: 10.5,
                                                        fontWeight: FontWeight.w500,
                                                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                                      ),
                                                    ),
                                                    if (details.isNotEmpty) ...[
                                                      const SizedBox(height: 5),
                                                      Text(
                                                        details,
                                                        style: TextStyle(
                                                          fontSize: 11.5,
                                                          height: 1.35,
                                                          color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                                                        ),
                                                      ),
                                                    ],
                                                    if (logUnlocker != null && logUnlocker.isNotEmpty) ...[
                                                      const SizedBox(height: 6),
                                                      Container(
                                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                        decoration: BoxDecoration(
                                                          color: const Color(0xFF10B981).withOpacity(0.12),
                                                          borderRadius: BorderRadius.circular(6),
                                                        ),
                                                        child: Row(
                                                          mainAxisSize: MainAxisSize.min,
                                                          children: [
                                                            Icon(
                                                              Icons.lock_open_rounded,
                                                              size: 12,
                                                              color: isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
                                                            ),
                                                            const SizedBox(width: 5),
                                                            Flexible(
                                                              child: Text(
                                                                '${tr('Dibuka oleh', 'Unlocked by')}: $logUnlocker',
                                                                style: TextStyle(
                                                                  fontSize: 10.5,
                                                                  fontWeight: FontWeight.w600,
                                                                  color: isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
                                                                ),
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                            ],
                          ),
                  ),
                ),
                const SizedBox(height: 18),

                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 44),
                    backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                    foregroundColor: isDark ? Colors.white : AppTheme.textPrimaryLight,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(tr('Tutup Rincian', 'Close Details'), style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        );
          },
        );
      },
    );
  }

  Widget _buildHistoryDetailRow(BuildContext context, String label, String value, {Color? valueColor}) {
    final isDark = AppTheme.isDark(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1.35,
              color: valueColor ?? (isDark ? Colors.white : AppTheme.textPrimaryLight),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHistoryTab() {
    final isDark = AppTheme.isDark(context);
    final now = DateTime.now();

    // 1. Base student history records from server (strictly completed or expired/ended only)
    final history = _controller.history.where((item) {
      final status = (item['status'] ?? '').toString().toLowerCase();
      final isCompleted = status == 'completed' || status == 'submitted';
      bool isEnded = item['is_expired'] == true || status == 'ended' || status == 'expired';
      final link = item['link'] is Map ? item['link'] as Map : null;
      final rawEnd = link?['end_time'] ?? item['end_time'];
      if (rawEnd != null) {
        final endDt = DateTime.tryParse(rawEnd.toString())?.toLocal();
        if (endDt != null && now.isAfter(endDt)) {
          isEnded = true;
        }
      }
      return isCompleted || isEnded;
    }).toList();
    final historyLinkIds = history
        .map((h) => h['link_id'] ?? h['link']?['id'] ?? h['id'])
        .whereType<int>()
        .toSet();

    // 2. Automatically merge completed or ended/expired exams from _controller.exams
    for (final exam in _controller.exams) {
      final examId = exam['id'];
      if (examId is! int || historyLinkIds.contains(examId)) continue;

      final progressStatus = (exam['progress']?['status'] ?? '').toString().toLowerCase();
      final bool isCompleted = progressStatus == 'completed' || progressStatus == 'submitted';
      bool isEnded = exam['is_expired'] == true;
      if (!isEnded && exam['end_time'] != null) {
        final endDt = DateTime.tryParse(exam['end_time'].toString())?.toLocal();
        if (endDt != null && now.isAfter(endDt)) {
          isEnded = true;
        }
      }

      if (isCompleted || isEnded) {
        final violationsCount = (exam['progress']?['violations_count'] as num?)?.toInt() ?? (exam['violations_count'] as num?)?.toInt() ?? 0;
        final bool isExamLocked = exam['is_locked'] == true || exam['progress']?['is_locked'] == true || (violationsCount > 0 && !isCompleted);
        history.add({
          'id': examId,
          'link_id': examId,
          'link': exam,
          'status': isExamLocked ? 'locked' : (isCompleted ? progressStatus : 'ended'),
          'is_expired': true,
          'is_locked': isExamLocked,
          'violations_count': violationsCount,
          'unlocked_by_name': exam['progress']?['unlocked_by_name'] ?? exam['unlocked_by_name'],
          'score': exam['progress']?['score'] ?? exam['score'],
          'created_at': exam['start_time'] ?? exam['created_at'],
          'updated_at': exam['end_time'],
          'elapsed_seconds': (exam['progress']?['elapsed_seconds'] as num?)?.toInt() ?? (exam['elapsed_seconds'] as num?)?.toInt() ?? 0,
        });
        historyLinkIds.add(examId);
      }
    }

    final filteredHistory = history.where((item) {
      if (_historySearchQuery.isEmpty) return true;
      final link = item['link'] ?? {};
      final title = (link['title'] ?? '').toString().toLowerCase();
      final subject = (link['subject'] ?? '').toString().toLowerCase();
      return title.contains(_historySearchQuery) || subject.contains(_historySearchQuery);
    }).toList();

    return RefreshIndicator(
      onRefresh: () => _controller.loadHistory(isManualRefresh: true),
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          // Live Search Bar for History (Targeted by Tour Step 2)
          Container(
            key: _tourKeys.historyKey,
            decoration: BoxDecoration(
              color: isDark ? AppTheme.surfaceDark : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _historySearchQuery.isNotEmpty
                    ? AppTheme.primaryGlow.withOpacity(0.6)
                    : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                width: _historySearchQuery.isNotEmpty ? 1.5 : 1,
              ),
              boxShadow: [
                if (!isDark)
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
              ],
            ),
            child: TextField(
              controller: _historySearchController,
              textInputAction: TextInputAction.search,
              onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
              onSubmitted: (_) => FocusScope.of(context).unfocus(),
              style: TextStyle(
                color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                fontSize: 13,
              ),
              decoration: InputDecoration(
                hintText: tr('Cari riwayat ujian atau mata pelajaran...', 'Search exam history or subjects...'),
                hintStyle: TextStyle(
                  color: isDark ? AppTheme.textMuted : AppTheme.textMutedLight,
                  fontSize: 13,
                ),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                  size: 20,
                ),
                suffixIcon: _historySearchQuery.isNotEmpty
                    ? IconButton(
                        icon: Icon(
                          Icons.clear_rounded,
                          color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                          size: 18,
                        ),
                        onPressed: () {
                          _historySearchController.clear();
                          setState(() => _historySearchQuery = '');
                        },
                      )
                    : null,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
              onChanged: (val) {
                setState(() => _historySearchQuery = val.trim().toLowerCase());
              },
            ),
          ),
          const SizedBox(height: 16),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                tr('Daftar Riwayat Ujian', 'Exam History'),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                ),
              ),
              if (_historySearchQuery.isNotEmpty)
                Text(
                  '${filteredHistory.length} ${tr('ditemukan', 'found')}',
                  style: const TextStyle(fontSize: 11, color: AppTheme.primaryGlow, fontWeight: FontWeight.bold),
                ),
            ],
          ),
          const SizedBox(height: 12),

          if ((!_controller.hasLoadedHistory && _controller.isHistoryLoading) || _controller.isHistoryManualRefreshing)
            const StudentHistoryCardSkeleton(count: 3, padding: EdgeInsets.zero)
          else if (history.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.history_toggle_off_rounded, size: 54, color: AppTheme.textSecondary),
                    const SizedBox(height: 14),
                    Text(
                      tr('Belum Ada Riwayat Ujian', 'No Exam History Yet'),
                      style: TextStyle(
                        color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tr(
                        'Hasil dan riwayat ujian yang telah Anda selesaikan atau telah berakhir akan tercatat di sini.',
                        'Results and records of exams you have completed or that have ended will appear here.',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.primaryBlue,
                        side: const BorderSide(color: AppTheme.primaryBlue),
                      ),
                      onPressed: () => _controller.loadHistory(isManualRefresh: true),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(tr('Muat Ulang Riwayat', 'Reload History')),
                    ),
                  ],
                ),
              ),
            )
          else if (filteredHistory.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32.0),
                child: Column(
                  children: [
                    const Icon(Icons.search_off_rounded, size: 44, color: AppTheme.textSecondary),
                    const SizedBox(height: 12),
                    Text(
                      tr('Tidak Ditemukan Hasil', 'No Results Found'),
                      style: TextStyle(
                        color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        'Tidak ada riwayat yang cocok dengan kata kunci "$_historySearchQuery".',
                        'No history matched "$_historySearchQuery".',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            ...filteredHistory.map((item) {
              final link = item['link'] ?? {};
              final rawStatus = (item['status'] ?? 'completed').toString().toLowerCase();
              final violationsCount = (item['violations_count'] as num?)?.toInt() ?? 0;
              final bool wasUnlocked = item['was_unlocked'] == true;
              final isCompleted = rawStatus == 'completed' || rawStatus == 'submitted';
              final isLocked = item['is_locked'] == true ||
                  rawStatus == 'locked' ||
                  rawStatus == 'terminated' ||
                  rawStatus == 'exited' ||
                  (violationsCount > 0 && !isCompleted && !wasUnlocked);
              final isEnded = !isLocked && (rawStatus == 'ended' || rawStatus == 'expired' || item['is_expired'] == true);
              final isInProgress = !isLocked && !isCompleted && !isEnded;

              final score = item['score'];

              // 4 Dynamic Status Badge Configuration
              final String statusLabel = isLocked
                  ? tr('TERKUNCI', 'LOCKED')
                  : (isInProgress
                      ? tr('SEDANG DIKERJAKAN', 'IN PROGRESS')
                      : (isCompleted
                          ? tr('SELESAI', 'COMPLETED')
                          : (isEnded ? tr('BERAKHIR', 'ENDED') : tr('AKTIF', 'ACTIVE'))));

              final Color statusColor = isLocked
                  ? AppTheme.dangerRed
                  : (isInProgress
                      ? const Color(0xFFF59E0B)
                      : (isCompleted
                          ? AppTheme.accentGreen
                          : (isEnded ? (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)) : AppTheme.primaryBlue)));

              final IconData statusIcon = isLocked
                  ? Icons.lock_rounded
                  : (isInProgress
                      ? Icons.play_circle_fill_rounded
                      : (isCompleted
                          ? Icons.check_circle_rounded
                          : (isEnded ? Icons.event_busy_rounded : Icons.timelapse_rounded)));

              // Date formatting
              final subject = localizeSubject(link['subject']?.toString());
              String dateFormattedText = tr('Waktu Fleksibel', 'Flexible Schedule');
              final rawDate = item['start_time'] ?? item['created_at'];
              if (rawDate != null) {
                try {
                  final dt = DateTime.parse(rawDate.toString()).toLocal();
                  dateFormattedText = '${DateFormat('d MMM yyyy, HH:mm', LocaleController.instance.intlLocale).format(dt)} WIB';
                } catch (_) {
                  final s = rawDate.toString().trim();
                  if (s.isNotEmpty && s != '-') {
                    dateFormattedText = s;
                  }
                }
              }

              // Duration spent calculation
              int elapsedSec = 0;
              if (item['elapsed_seconds'] is int) {
                elapsedSec = item['elapsed_seconds'] as int;
              } else if (item['elapsed_seconds'] is num) {
                elapsedSec = (item['elapsed_seconds'] as num).toInt();
              } else if (rawDate != null) {
                try {
                  final startDt = DateTime.parse(rawDate.toString()).toLocal();
                  final rawEnd = item['end_time'] ?? item['updated_at'];
                  final endDt = (isCompleted && rawEnd != null)
                      ? DateTime.parse(rawEnd.toString()).toLocal()
                      : DateTime.now();
                  elapsedSec = endDt.difference(startDt).inSeconds;
                  if (elapsedSec < 0) elapsedSec = 0;
                } catch (_) {}
              }

              String durationFormatted;
              if (isLocked) {
                durationFormatted = tr('Terkunci', 'Locked');
              } else if (isInProgress) {
                if (elapsedSec <= 0) {
                  durationFormatted = tr('Sedang Berjalan', 'In Progress');
                } else {
                  final hours = elapsedSec ~/ 3600;
                  final minutes = (elapsedSec % 3600) ~/ 60;
                  if (hours > 0) {
                    durationFormatted = tr('${hours}j ${minutes}m', '${hours}h ${minutes}m');
                  } else {
                    durationFormatted = tr('$minutes Menit', '$minutes Min');
                  }
                }
              } else if (isEnded && elapsedSec <= 0) {
                durationFormatted = tr('Tidak Dikerjakan', 'Not Attempted');
              } else if (elapsedSec <= 0) {
                durationFormatted = tr('< 1 Menit', '< 1 Min');
              } else {
                final hours = elapsedSec ~/ 3600;
                final minutes = (elapsedSec % 3600) ~/ 60;
                if (hours > 0) {
                  durationFormatted = tr('${hours}j ${minutes}m', '${hours}h ${minutes}m');
                } else {
                  durationFormatted = tr('$minutes Menit', '$minutes Min');
                }
              }

              // Score / Result text
              String scoreText;
              if (score != null) {
                scoreText = '$score / 100';
              } else if (isLocked) {
                scoreText = tr('Sesi Terhenti', 'Session Stopped');
              } else if (isInProgress) {
                scoreText = tr('Sedang Ujian', 'In Exam');
              } else if (isEnded) {
                scoreText = tr('Waktu Habis', 'Time Expired');
              } else {
                scoreText = tr('Terkirim', 'Submitted');
              }

              // Integrity summary
              String integritySummary;
              Color integritySummaryColor;
              IconData integritySummaryIcon;

              if (isLocked) {
                integritySummary = violationsCount > 0
                    ? tr('$violationsCount Pelanggaran', '$violationsCount Violation(s)')
                    : tr('Sesi Terkunci', 'Session Locked');
                integritySummaryColor = AppTheme.dangerRed;
                integritySummaryIcon = Icons.gpp_bad_rounded;
              } else if (violationsCount > 0) {
                integritySummary = tr('$violationsCount Pelanggaran', '$violationsCount Violation(s)');
                integritySummaryColor = const Color(0xFFF59E0B);
                integritySummaryIcon = Icons.gpp_maybe_rounded;
              } else if (isEnded && elapsedSec <= 0) {
                integritySummary = tr('Tidak Mengerjakan', 'Not Attempted');
                integritySummaryColor = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
                integritySummaryIcon = Icons.remove_circle_outline_rounded;
              } else {
                integritySummary = tr('Integritas Bersih (0)', 'Clean Integrity (0)');
                integritySummaryColor = isDark ? AppTheme.textSecondary : const Color(0xFF64748B);
                integritySummaryIcon = Icons.verified_user_rounded;
              }

              final Color scoreColor = score != null
                  ? AppTheme.accentGreen
                  : (isLocked
                      ? AppTheme.dangerRed
                      : (isInProgress
                          ? const Color(0xFFF59E0B)
                          : (isEnded
                              ? (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B))
                              : const Color(0xFF38BDF8))));

              final IconData scoreIcon = score != null
                  ? Icons.military_tech_rounded
                  : (isLocked
                      ? Icons.error_outline_rounded
                      : (isInProgress
                          ? Icons.timelapse_rounded
                          : (isEnded
                              ? Icons.event_busy_rounded
                              : Icons.task_alt_rounded)));

              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                  child: Ink(
                    decoration: BoxDecoration(
                      gradient: isDark
                          ? const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(0xFF1E293B),
                                Color(0xFF0F172A),
                              ],
                            )
                          : const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Colors.white,
                                Color(0xFFF8FAFC),
                              ],
                            ),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isLocked
                            ? AppTheme.dangerRed.withOpacity(0.5)
                            : (isInProgress
                                ? const Color(0xFFF59E0B).withOpacity(0.5)
                                : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0))),
                        width: isLocked || isInProgress ? 1.5 : 1,
                      ),
                      boxShadow: [
                        if (isLocked)
                          BoxShadow(
                            color: AppTheme.dangerRed.withOpacity(0.08),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          )
                        else if (isInProgress)
                          BoxShadow(
                            color: const Color(0xFFF59E0B).withOpacity(0.08),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          )
                        else if (!isDark)
                          BoxShadow(
                            color: Colors.black.withOpacity(0.04),
                            blurRadius: 12,
                            offset: const Offset(0, 3),
                          ),
                      ],
                    ),
                    child: InkWell(
                      onTap: () => _showHistoryDetailModal(item),
                      borderRadius: BorderRadius.circular(16),
                      splashColor: statusColor.withOpacity(0.12),
                      highlightColor: statusColor.withOpacity(0.06),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Top Badges Row: Subject Badge + Status Badge
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryShiei.withOpacity(0.15),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: AppTheme.primaryShiei.withOpacity(0.35)),
                                  ),
                                  child: Text(
                                    subject.toUpperCase(),
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: AppTheme.primaryGlow,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                                  decoration: BoxDecoration(
                                    color: statusColor.withOpacity(0.15),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: statusColor.withOpacity(0.4), width: 1),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(statusIcon, size: 12, color: statusColor),
                                      const SizedBox(width: 4),
                                      Text(
                                        statusLabel,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: statusColor,
                                          letterSpacing: 0.4,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),

                            // Title & Date Row
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: statusColor.withOpacity(0.15),
                                    border: Border.all(color: statusColor.withOpacity(0.35)),
                                  ),
                                  child: Icon(statusIcon, color: statusColor, size: 20),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        link['title'] ?? tr('Ujian Digital', 'Digital Exam'),
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                          color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.schedule_rounded,
                                            size: 13,
                                            color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            dateFormattedText,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),

                            // Bento Metadata Strip (Waktu Pengerjaan & STATUS)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF090D16).withOpacity(0.6) : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isDark ? const Color(0xFF334155).withOpacity(0.7) : const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Row(
                                children: [
                                  // Duration spent
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          tr('WAKTU PENGERJAAN', 'TIME SPENT'),
                                          style: const TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                            color: AppTheme.textMuted,
                                            letterSpacing: 0.3,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Row(
                                          children: [
                                            const Icon(Icons.timelapse_rounded, size: 13, color: AppTheme.primaryGlow),
                                            const SizedBox(width: 4),
                                            Text(
                                              durationFormatted,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    width: 1,
                                    height: 26,
                                    color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                                  ),
                                  const SizedBox(width: 12),
                                  // Score or Result Status
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'STATUS',
                                          style: TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                            color: AppTheme.textMuted,
                                            letterSpacing: 0.3,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Row(
                                          children: [
                                            Icon(
                                              scoreIcon,
                                              size: 13,
                                              color: scoreColor,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              scoreText,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                                color: scoreColor,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),

                            // Bottom Footer: Integrity badge + CTA button
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      integritySummaryIcon,
                                      size: 14,
                                      color: integritySummaryColor,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      integritySummary,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: integritySummaryColor,
                                      ),
                                    ),
                                  ],
                                ),
                                Row(
                                  children: [
                                    Text(
                                      tr('Lihat Rincian', 'View Details'),
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                        color: AppTheme.primaryGlow,
                                      ),
                                    ),
                                    const SizedBox(width: 3),
                                    const Icon(Icons.chevron_right_rounded, size: 16, color: AppTheme.primaryGlow),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
        ],
      ),
    );
  }

  Widget _buildProfileTab(Map<String, dynamic>? user) {
    if (user == null || _controller.isProfileManualRefreshing) {
      return RefreshIndicator(
        color: AppTheme.primaryShiei,
        onRefresh: () => _controller.refreshProfile(isManualRefresh: true),
        child: const StudentProfileSkeleton(),
      );
    }

    final school = user['school'] as Map<String, dynamic>?;
    final schoolName = school?['name'] ?? 'SEKOLAH DIGITAL SHIEI';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDark = AppTheme.isDark(context);
        return RefreshIndicator(
          color: AppTheme.primaryShiei,
          onRefresh: () => _controller.refreshProfile(isManualRefresh: true),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: constraints.maxHeight > 50 ? constraints.maxHeight - 40 : 400,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Digital Exam Pass ID Card (Official Exam Passport)
                    Container(
                      key: _tourKeys.profileCardKey,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        gradient: isDark
                            ? const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color(0xFF1E293B),
                                  Color(0xFF0F172A),
                                  Color(0xFF0B1120),
                                ],
                              )
                            : const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Colors.white,
                                  Color(0xFFF8FAFC),
                                  Color(0xFFF1F5F9),
                                ],
                              ),
                        border: Border.all(
                          color: isDark ? AppTheme.primaryShiei.withOpacity(0.4) : AppTheme.primaryShiei.withOpacity(0.25),
                          width: 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: isDark ? AppTheme.primaryShiei.withOpacity(0.16) : AppTheme.primaryShiei.withOpacity(0.08),
                            blurRadius: 28,
                            offset: const Offset(0, 8),
                          ),
                          BoxShadow(
                            color: isDark ? Colors.black45 : Colors.black.withOpacity(0.04),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Card Top Header Ribbon
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                            decoration: BoxDecoration(
                              color: isDark ? AppTheme.surfaceCard.withOpacity(0.6) : const Color(0xFFF1F5F9),
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(21)),
                              border: Border(
                                bottom: BorderSide(
                                  color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                  width: 1,
                                ),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(6),
                                      decoration: BoxDecoration(
                                        color: AppTheme.primaryShiei.withOpacity(0.2),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Icon(Icons.school_rounded, color: AppTheme.primaryGlow, size: 16),
                                    ),
                                    const SizedBox(width: 8),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          schoolName.toUpperCase(),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                                            letterSpacing: 0.6,
                                          ),
                                        ),
                                        Text(
                                          tr('KARTU TANDA PESERTA', 'STUDENT EXAM PASS'),
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w600,
                                            color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                                            letterSpacing: 0.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: AppTheme.accentGreen.withOpacity(0.18),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: AppTheme.accentGreen.withOpacity(0.4)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.verified_rounded, color: AppTheme.accentGreen, size: 12),
                                      const SizedBox(width: 4),
                                      Text(
                                        tr('AKTIF', 'ACTIVE'),
                                        style: const TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold,
                                          color: AppTheme.accentGreen,
                                          letterSpacing: 0.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Student Main Profile Info
                          Padding(
                            padding: const EdgeInsets.all(20),
                            child: Row(
                              children: [
                                Container(
                                  width: 68,
                                  height: 68,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        AppTheme.primaryGlow.withOpacity(0.35),
                                        AppTheme.primaryShiei.withOpacity(0.15),
                                      ],
                                    ),
                                    border: Border.all(
                                      color: AppTheme.primaryShiei.withOpacity(0.6),
                                      width: 2,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: AppTheme.primaryShiei.withOpacity(0.25),
                                        blurRadius: 14,
                                      ),
                                    ],
                                  ),
                                  child: const Center(
                                    child: Icon(Icons.person_rounded, size: 38, color: AppTheme.primaryGlow),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        user['name'] ?? tr('Peserta Ujian', 'Exam Participant'),
                                        style: TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w800,
                                          color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                                          letterSpacing: 0.3,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: isDark ? const Color(0xFF0F172A) : Colors.white,
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(
                                            color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                                          ),
                                        ),
                                        child: Text(
                                          'NISN: ${user['nisn'] ?? '-'}',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
                                            fontFamily: 'monospace',
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Row(
                                        children: [
                                          const Icon(Icons.lock_person_rounded, size: 13, color: AppTheme.primaryGlow),
                                          const SizedBox(width: 4),
                                          Text(
                                            tr('Peran: Siswa / Peserta Didik', 'Role: Student'),
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: isDark ? AppTheme.textSecondary.withOpacity(0.9) : AppTheme.textSecondaryLight,
                                            ),
                                          ),
                                        ],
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



                    // 1.5 Statistik Integritas & Kerajinan Ujian (Interactive Card)
                    const SizedBox(height: 18),
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 8),
                      child: Text(
                        tr('STATISTIK INTEGRITAS UJIAN', 'EXAM INTEGRITY STATISTICS'),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                    _buildProfileIntegrityStatsCard(isDark),

                    // 2. Pengaturan Akun & Preferensi (Grouped Bento Surface)
                    const SizedBox(height: 18),
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 8),
                      child: Text(
                        tr('PENGATURAN & PREFERENSI', 'SETTINGS & PREFERENCES'),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        color: isDark ? AppTheme.surfaceDark : Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          // Ubah Kata Sandi
                          Material(
                            color: Colors.transparent,
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(17)),
                            child: InkWell(
                              onTap: () => ChangePasswordDialog.show(context),
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(17)),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEA580C).withValues(alpha: isDark ? 0.2 : 0.1),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Icon(Icons.lock_reset_rounded, color: Color(0xFFEA580C), size: 19),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            tr('Ubah Kata Sandi', 'Change Password'),
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: isDark ? Colors.white : const Color(0xFF0F172A),
                                            ),
                                          ),
                                          const SizedBox(height: 1),
                                          Text(
                                            tr(
                                              'Perbarui kata sandi akun untuk keamanan ujian',
                                              'Update your account password for exam security',
                                            ),
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      color: isDark ? AppTheme.textSecondary : const Color(0xFF94A3B8),
                                      size: 20,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Divider(height: 1, indent: 62, color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9)),

                          // Pengaturan & Info Aplikasi
                          Material(
                            color: Colors.transparent,
                            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(17)),
                            child: InkWell(
                              onTap: () => Navigator.of(context).pushNamed(AppRoutes.settings),
                              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(17)),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF64748B).withValues(alpha: isDark ? 0.2 : 0.1),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Icon(Icons.tune_rounded, color: Color(0xFF64748B), size: 19),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            tr('Pengaturan & Info Aplikasi', 'Settings & App Info'),
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: isDark ? Colors.white : const Color(0xFF0F172A),
                                            ),
                                          ),
                                          const SizedBox(height: 1),
                                          Text(
                                            tr(
                                              'Versi aplikasi, cache data, dan preferensi umum',
                                              'App version, data cache, and general preferences',
                                            ),
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      color: isDark ? AppTheme.textSecondary : const Color(0xFF94A3B8),
                                      size: 20,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                // Action Buttons at Bottom
                Padding(
                  padding: const EdgeInsets.only(top: 24, bottom: 8),
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFEF4444),
                      backgroundColor: const Color(0xFFEF4444).withValues(alpha: isDark ? 0.12 : 0.06),
                      side: BorderSide(
                        color: const Color(0xFFEF4444).withValues(alpha: isDark ? 0.35 : 0.25),
                        width: 1.2,
                      ),
                      minimumSize: const Size(double.infinity, 46),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _confirmLogout,
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: Text(
                      tr('Keluar dari Akun Ujian', 'Sign Out of Exam Account'),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

  Widget _buildProfileIntegrityStatsCard(bool isDark) {
    final history = _controller.history;
    final cardBg = isDark ? AppTheme.surfaceDark : Colors.white;
    final cardBorder = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final innerBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final subColor = isDark ? AppTheme.textSecondary : const Color(0xFF64748B);

    if (_controller.isHistoryLoading && !_controller.hasLoadedHistory) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: cardBorder),
        ),
        child: Row(
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primaryGlow),
            ),
            const SizedBox(width: 12),
            Text(
              tr('Memuat grafik kedisiplinan ujian...', 'Loading exam integrity chart...'),
              style: TextStyle(fontSize: 12, color: subColor),
            ),
          ],
        ),
      );
    }

    if (history.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: cardBorder),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: AppTheme.primaryShiei.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.insights_rounded, color: AppTheme.primaryGlow, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Belum Ada Data Grafik Ujian', 'No Exam Chart Data Yet'),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: titleColor),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr(
                      'Statistik ketertiban tanpa peringatan otomatis muncul setelah ujian selesai.',
                      'Compliance statistics will appear automatically after you complete an exam.',
                    ),
                    style: TextStyle(fontSize: 11.2, color: subColor, height: 1.35),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    int participatedCount = 0;
    int cleanCompletedCount = 0;
    int totalViolations = 0;
    int currentCleanStreak = 0;
    bool streakBroken = false;

    for (final item in history) {
      final rawStatus = (item['status'] ?? 'completed').toString().toLowerCase();
      final violationsCount = (item['violations_count'] as num?)?.toInt() ?? 0;
      final violationLogs = (item['violation_logs'] as List?) ?? const [];
      final isLocked = item['is_locked'] == true ||
          rawStatus == 'locked' ||
          rawStatus == 'terminated' ||
          rawStatus == 'exited';
      final isCompleted = rawStatus == 'completed' || rawStatus == 'submitted';
      final isEnded = rawStatus == 'ended' || rawStatus == 'expired' || item['is_expired'] == true;
      final elapsedSec = (item['elapsed_seconds'] as num?)?.toInt() ?? 0;
      final hasViolation = isLocked || violationsCount > 0 || violationLogs.isNotEmpty;
      final isMissed = isEnded && !isCompleted && !isLocked && elapsedSec <= 0;

      if (!isMissed) {
        participatedCount++;
        totalViolations += violationsCount;
      }
      if (isCompleted && !hasViolation) {
        cleanCompletedCount++;
        if (!streakBroken) {
          currentCleanStreak++;
        }
      } else if (!isMissed) {
        streakBroken = true;
      }
    }

    final cleanRate = participatedCount > 0
        ? ((cleanCompletedCount / participatedCount) * 100).round().clamp(0, 100)
        : 0;

    // Show up to 12 most recent exams in chronological left-to-right order
    final recentItems = history.take(12).toList().reversed.toList();
    final selectedIdx = (_selectedIntegrityBarIndex != null &&
            _selectedIntegrityBarIndex! >= 0 &&
            _selectedIntegrityBarIndex! < recentItems.length)
        ? _selectedIntegrityBarIndex!
        : recentItems.length - 1;
    final selectedItem = recentItems[selectedIdx];

    Color resolveBarColor(Map<String, dynamic> item) {
      final rawStatus = (item['status'] ?? 'completed').toString().toLowerCase();
      final violationsCount = (item['violations_count'] as num?)?.toInt() ?? 0;
      final violationLogs = (item['violation_logs'] as List?) ?? const [];
      final isLocked = item['is_locked'] == true ||
          rawStatus == 'locked' ||
          rawStatus == 'terminated' ||
          rawStatus == 'exited';
      final isCompleted = rawStatus == 'completed' || rawStatus == 'submitted';
      final isEnded = rawStatus == 'ended' || rawStatus == 'expired' || item['is_expired'] == true;
      final elapsedSec = (item['elapsed_seconds'] as num?)?.toInt() ?? 0;

      if (isLocked) return AppTheme.dangerRed;
      if (isCompleted && violationsCount == 0 && violationLogs.isEmpty) return AppTheme.accentGreen;
      if (isCompleted) return const Color(0xFFF59E0B);
      if (isEnded && elapsedSec <= 0) return const Color(0xFF94A3B8);
      return AppTheme.primaryBlue;
    }

    double resolveIntegrityScore(Map<String, dynamic> item) {
      final rawStatus = (item['status'] ?? 'completed').toString().toLowerCase();
      final violationsCount = (item['violations_count'] as num?)?.toInt() ?? 0;
      final violationLogs = (item['violation_logs'] as List?) ?? const [];
      final isLocked = item['is_locked'] == true ||
          rawStatus == 'locked' ||
          rawStatus == 'terminated' ||
          rawStatus == 'exited';
      final isCompleted = rawStatus == 'completed' || rawStatus == 'submitted';
      final isEnded = rawStatus == 'ended' || rawStatus == 'expired' || item['is_expired'] == true;
      final elapsedSec = (item['elapsed_seconds'] as num?)?.toInt() ?? 0;

      if (isLocked) return 22.0;
      if (isCompleted && violationsCount == 0 && violationLogs.isEmpty) return 100.0;
      if (isCompleted) {
        final effectiveWarnings = math.max(violationsCount, violationLogs.isNotEmpty ? 1 : 0);
        return (85.0 - ((effectiveWarnings - 1) * 15.0)).clamp(35.0, 85.0);
      }
      if (isEnded && elapsedSec <= 0) return 10.0;
      return 65.0;
    }

    String resolveDurationSummary(Map<String, dynamic> item) {
      final elapsedSec = (item['elapsed_seconds'] as num?)?.toInt() ?? 0;
      if (elapsedSec <= 0) return '0m';
      final elapsedMin = math.max(1, (elapsedSec / 60).round());
      if (elapsedMin >= 60) {
        final hours = elapsedMin ~/ 60;
        final remMin = elapsedMin % 60;
        final h = tr('j', 'h');
        return remMin == 0 ? '$hours$h' : '$hours$h ${remMin}m';
      }
      return '${elapsedMin}m';
    }

    String resolveBarStatusText(Map<String, dynamic> item) {
      final rawStatus = (item['status'] ?? 'completed').toString().toLowerCase();
      final violationsCount = (item['violations_count'] as num?)?.toInt() ?? 0;
      final violationLogs = (item['violation_logs'] as List?) ?? const [];
      final isLocked = item['is_locked'] == true ||
          rawStatus == 'locked' ||
          rawStatus == 'terminated' ||
          rawStatus == 'exited';
      final isCompleted = rawStatus == 'completed' || rawStatus == 'submitted';
      final isEnded = rawStatus == 'ended' || rawStatus == 'expired' || item['is_expired'] == true;
      final elapsedSec = (item['elapsed_seconds'] as num?)?.toInt() ?? 0;

      if (isLocked) return tr('Terkunci | $violationsCount pelanggaran', 'Locked | $violationsCount violation(s)');
      if (isCompleted && violationsCount == 0 && violationLogs.isEmpty) return tr('Tertib | 0 Peringatan', 'Clean | 0 Warnings');
      if (isCompleted) return tr('Selesai | $violationsCount Peringatan', 'Completed | $violationsCount Warning(s)');
      if (isEnded && elapsedSec <= 0) return tr('Tidak Dikerjakan', 'Not Attempted');
      return tr('Sedang Berlangsung', 'In Progress');
    }

    final chartPoints = List<IntegrityChartPoint>.generate(recentItems.length, (idx) {
      final barItem = recentItems[idx];
      final barLink = barItem['link'] is Map ? barItem['link'] as Map : const {};
      final rawSubject = (barLink['subject'] ?? 'U${idx + 1}').toString().trim();
      final shortLabel = rawSubject.length > 5
          ? rawSubject.substring(0, 5).toUpperCase()
          : (rawSubject.isNotEmpty ? rawSubject.toUpperCase() : 'U${idx + 1}');
      return IntegrityChartPoint(
        label: shortLabel,
        title: barLink['title']?.toString() ?? tr('Ujian Digital', 'Digital Exam'),
        subject: rawSubject.isNotEmpty ? rawSubject : tr('Umum', 'General'),
        statusText: resolveBarStatusText(barItem),
        durationSummary: resolveDurationSummary(barItem),
        value: resolveIntegrityScore(barItem),
        color: resolveBarColor(barItem),
        rawItem: barItem,
      );
    });

    final selLink = selectedItem['link'] is Map ? selectedItem['link'] as Map : const {};
    final selTitle = selLink['title']?.toString() ?? tr('Ujian Digital', 'Digital Exam');
    final selSubject = selLink['subject']?.toString() ?? tr('Umum', 'General');
    final selColor = resolveBarColor(selectedItem);
    final selStatusText = resolveBarStatusText(selectedItem);

    final rateColor = cleanRate >= 85
        ? AppTheme.accentGreen
        : (cleanRate >= 60 ? const Color(0xFFF59E0B) : AppTheme.dangerRed);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Header & Streak Pill
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Kedisiplinan Ujian', 'Exam Integrity'),
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: titleColor),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tr(
                        'Riwayat kedisiplinan & waktu kerja — ketuk/geser grafik',
                        'Integrity & duration history — tap or drag chart',
                      ),
                      style: TextStyle(fontSize: 11, color: subColor),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: rateColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: rateColor.withValues(alpha: 0.35)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      currentCleanStreak > 0
                          ? Icons.local_fire_department_rounded
                          : Icons.shield_outlined,
                      size: 14,
                      color: rateColor,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      currentCleanStreak > 0
                          ? tr('$currentCleanStreak× Beruntun Tertib', '$currentCleanStreak× Clean Streak')
                          : tr('$cleanRate% Bersih', '$cleanRate% Clean'),
                      style: TextStyle(fontSize: 10.8, fontWeight: FontWeight.w800, color: rateColor),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Summary KPI Chips Row
          Row(
            children: [
              Expanded(
                child: _buildStatMiniTile(
                  label: tr('Ujian Tertib', 'Clean Exams'),
                  value: '$cleanCompletedCount / $participatedCount',
                  color: AppTheme.accentGreen,
                  innerBg: innerBg,
                  border: cardBorder,
                  subColor: subColor,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildStatMiniTile(
                  label: tr('Skor Disiplin', 'Integrity Score'),
                  value: '$cleanRate%',
                  color: rateColor,
                  innerBg: innerBg,
                  border: cardBorder,
                  subColor: subColor,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildStatMiniTile(
                  label: tr('Total Peringatan', 'Total Warnings'),
                  value: '$totalViolations',
                  color: totalViolations == 0 ? AppTheme.accentGreen : AppTheme.dangerRed,
                  innerBg: innerBg,
                  border: cardBorder,
                  subColor: subColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Interactive Trading-Style Area Line Chart
          IntegrityLineChart(
            points: chartPoints,
            selectedIndex: selectedIdx,
            isDark: isDark,
            onSelectIndex: (idx) => setState(() => _selectedIntegrityBarIndex = idx),
          ),
          const SizedBox(height: 10),

          // Selected Node Detail Row
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _showHistoryDetailModal(selectedItem),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(
                color: innerBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: cardBorder),
              ),
              child: Row(
                children: [
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(color: selColor, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$selSubject | $selTitle',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: titleColor),
                        ),
                        Text(
                          selStatusText,
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: selColor),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    tr('Detail ›', 'Details ›'),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.primaryGlow,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatMiniTile({
    required String label,
    required String value,
    required Color color,
    required Color innerBg,
    required Color border,
    required Color subColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: innerBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: subColor),
          ),
        ],
      ),
    );
  }

  Widget _buildExamCard(Map<String, dynamic> exam) {
    final isDark = AppTheme.isDark(context);
    final subject = localizeSubject(exam['subject']?.toString());
    final className = exam['class_major']?['name'] ?? tr('Semua Kelas', 'All Classes');
    final teacherName = (exam['teacher_name'] ?? exam['creator']?['name'])?.toString();
    final duration = exam['duration'] ?? exam['duration_minutes'] ?? 60;
    final startTime = exam['start_time'];
    final endTime = exam['end_time'];

    // Format comprehensive date & time schedule
    String dateFormatted = tr('Sesuai Jadwal', 'Scheduled');
    String timeWindowFormatted = tr('Waktu Fleksibel', 'Flexible Schedule');
    if (startTime != null) {
      try {
        final startDt = DateTime.parse(startTime.toString()).toLocal();
        dateFormatted = DateFormat('d MMM yyyy', LocaleController.instance.intlLocale).format(startDt);
        final startHm = DateFormat('HH:mm').format(startDt);
        if (endTime != null) {
          final endDt = DateTime.parse(endTime.toString()).toLocal();
          final endHm = DateFormat('HH:mm').format(endDt);
          timeWindowFormatted = '$startHm - $endHm WIB';
        } else {
          timeWindowFormatted = tr('Mulai pk $startHm WIB', 'Starts $startHm WIB');
        }
      } catch (_) {
        dateFormatted = tr('Sesuai Jadwal', 'Scheduled');
        timeWindowFormatted = tr('Waktu Fleksibel', 'Flexible Schedule');
      }
    }

    final isLocked = exam['is_locked'] == true;
    final isUpcoming = exam['is_upcoming'] == true;
    final isExpired = exam['is_expired'] == true;
    final isAvailable = exam['is_available'] == true;
    final progressStatus = (exam['progress']?['status'] ?? '').toString().toLowerCase();
    final isInProgress = progressStatus == 'in_progress' && !isLocked;

    final rawToken = exam['token'];
    final tokenMode = exam['token_mode'];
    final bool requiresToken = (exam['requires_token'] == true) ||
        (rawToken != null &&
            rawToken.toString().trim().isNotEmpty &&
            tokenMode != 'none') ||
        tokenMode == 'rotating_5m';

    String tokenModeLabel;
    IconData tokenModeIcon;
    Color tokenModeColor;

    if (requiresToken) {
      tokenModeLabel = tr('Wajib Token', 'Token Required');
      tokenModeIcon = Icons.vpn_key_rounded;
      tokenModeColor = AppTheme.accentYellow;
    } else {
      tokenModeLabel = tr('Tanpa Token', 'No Token');
      tokenModeIcon = Icons.lock_open_rounded;
      tokenModeColor = AppTheme.accentGreen;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.surfaceDark : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isLocked
              ? AppTheme.dangerRed.withValues(alpha: 0.6)
              : (isInProgress
                  ? const Color(0xFFF59E0B).withValues(alpha: 0.6)
                  : (isAvailable
                      ? AppTheme.primaryBlue.withValues(alpha: 0.45)
                      : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)))),
          width: isLocked || isInProgress || isAvailable ? 1.5 : 1,
        ),
        boxShadow: [
          if (isAvailable && !isLocked)
            BoxShadow(
              color: AppTheme.primaryBlue.withValues(alpha: isDark ? 0.08 : 0.12),
              blurRadius: 14,
              offset: const Offset(0, 4),
            )
          else if (!isDark)
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row: Subject Badge, Class Badge, Status Badge
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Subject Badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.primaryBlue.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.primaryBlue.withValues(alpha: 0.3), width: 0.8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.menu_book_rounded, size: 12, color: AppTheme.primaryBlue),
                    const SizedBox(width: 4),
                    Text(
                      subject,
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              // Class / Target Audience Badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF8B5CF6).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF8B5CF6).withValues(alpha: 0.3), width: 0.8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.school_rounded, size: 12, color: Color(0xFFA78BFA)),
                    const SizedBox(width: 4),
                    Text(
                      className,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isDark ? const Color(0xFFA78BFA) : const Color(0xFF7C3AED),
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              // Status Badge
              _buildStatusBadge(
                isLocked: isLocked,
                isInProgress: isInProgress,
                isUpcoming: isUpcoming,
                isExpired: isExpired,
                isAvailable: isAvailable,
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Exam Title
          Text(
            exam['title'] ?? tr('Ujian Tanpa Judul', 'Untitled Exam'),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.white : AppTheme.textPrimaryLight,
              height: 1.3,
            ),
          ),

          // Teacher / Creator Name (if present)
          if (teacherName != null && teacherName.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  Icons.person_pin_rounded,
                  size: 13,
                  color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                ),
                const SizedBox(width: 4),
                Text(
                  '${tr('Pengampu', 'Teacher')}: $teacherName',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),

          // Detailed Info Box (Bento Details)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF090D1A) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0)),
            ),
            child: Column(
              children: [
                // Top Row: Duration & Token Mode
                Row(
                  children: [
                    // Duration
                    Expanded(
                      child: Row(
                        children: [
                          const Icon(Icons.timer_rounded, size: 14, color: Color(0xFFF59E0B)),
                          const SizedBox(width: 6),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('Alokasi Waktu', 'Time Allocation'),
                                style: TextStyle(
                                  fontSize: 9.5,
                                  color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                                ),
                              ),
                              Text(
                                FormatUtils.formatDurationHoursMinutes(duration),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: isDark ? Colors.white : AppTheme.textPrimaryLight,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Container(
                      height: 24,
                      width: 1,
                      color: isDark ? const Color(0xFF1E293B) : const Color(0xFFCBD5E1),
                    ),
                    const SizedBox(width: 12),
                    // Token Mode
                    Expanded(
                      child: Row(
                        children: [
                          Icon(tokenModeIcon, size: 14, color: tokenModeColor),
                          const SizedBox(width: 6),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('Pengaturan Token', 'Token Policy'),
                                style: TextStyle(
                                  fontSize: 9.5,
                                  color: isDark ? AppTheme.textSecondary : AppTheme.textSecondaryLight,
                                ),
                              ),
                              Text(
                                tokenModeLabel,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: tokenModeColor,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Divider(
                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
                    height: 1,
                  ),
                ),
                // Bottom Row: Date & Time Window
                Row(
                  children: [
                    const Icon(Icons.event_note_rounded, size: 14, color: Color(0xFF38BDF8)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            dateFormatted,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155),
                            ),
                          ),
                          Text(
                            timeWindowFormatted,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Security Violation Lock Notice (if locked)
          if (isLocked) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isDark ? AppTheme.dangerDark.withValues(alpha: 0.25) : const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isDark ? AppTheme.dangerRed.withValues(alpha: 0.4) : const Color(0xFFFECACA),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.lock_rounded, color: AppTheme.dangerRed, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Sesi Ujian Terkunci', 'Exam Session Locked'),
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.dangerRed),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _formatLockReason(exam['lock_reason']?.toString()),
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B),
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 14),

          // Primary CTA Action Button
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: isLocked
                    ? AppTheme.dangerRed
                    : (isInProgress
                        ? const Color(0xFFF59E0B)
                        : (isAvailable
                            ? AppTheme.primaryBlue
                            : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)))),
                foregroundColor: isAvailable || isInProgress || isLocked
                    ? Colors.white
                    : (isDark ? Colors.white60 : const Color(0xFF475569)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                elevation: isAvailable || isInProgress ? 2 : 0,
              ),
              onPressed: () => _enterExam(exam),
              icon: Icon(
                isLocked
                    ? Icons.lock_open_rounded
                    : (isInProgress
                        ? Icons.play_circle_fill_rounded
                        : (isAvailable
                            ? (requiresToken ? Icons.vpn_key_rounded : Icons.play_arrow_rounded)
                            : (isExpired ? Icons.event_busy_rounded : Icons.schedule_rounded))),
                size: 18,
              ),
              label: Text(
                isLocked
                    ? tr('Lihat Status Terkunci', 'View Locked Status')
                    : (isInProgress
                        ? tr('Lanjutkan Pengerjaan', 'Continue Exam')
                        : (isAvailable
                            ? (requiresToken
                                ? tr('Mulai (Masukkan Token)', 'Start (Enter Token)')
                                : tr('Mulai Mengerjakan', 'Start Exam'))
                            : (isExpired
                                ? tr('Ujian Telah Berakhir', 'Exam Has Ended')
                                : tr('Belum Waktunya ($timeWindowFormatted)', 'Not Yet Open ($timeWindowFormatted)')))),
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBadge({
    required bool isLocked,
    required bool isInProgress,
    required bool isUpcoming,
    required bool isExpired,
    required bool isAvailable,
  }) {
    if (isLocked) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: AppTheme.dangerRed.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AppTheme.dangerRed.withValues(alpha: 0.4), width: 0.8),
        ),
        child: Text(tr('TERKUNCI', 'LOCKED'), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppTheme.dangerRed)),
      );
    }
    if (isInProgress) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4), width: 0.8),
        ),
        child: Text(tr('SEDANG DIKERJAKAN', 'IN PROGRESS'), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFFBBF24))),
      );
    }
    if (isAvailable) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: AppTheme.accentGreen.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AppTheme.accentGreen.withValues(alpha: 0.4), width: 0.8),
        ),
        child: Text(tr('AKTIF', 'ACTIVE'), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppTheme.accentGreen)),
      );
    }
    if (isExpired) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: const Color(0xFF64748B).withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFF64748B).withValues(alpha: 0.3), width: 0.8),
        ),
        child: Text(tr('BERAKHIR', 'ENDED'), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF94A3B8))),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: const Color(0xFF38BDF8).withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.3), width: 0.8),
      ),
      child: Text(tr('AKAN DATANG', 'UPCOMING'), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8))),
    );
  }
}
