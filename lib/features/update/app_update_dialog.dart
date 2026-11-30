import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../core/i18n/locale_controller.dart';
import '../../core/update/app_update_service.dart';
import '../../shared/theme/app_theme.dart';

class AppUpdateDialog extends StatefulWidget {
  final AppUpdateInfo updateInfo;

  const AppUpdateDialog({
    super.key,
    required this.updateInfo,
  });

  static const _storage = FlutterSecureStorage();
  static String _dismissKey(String version) => 'update_dismissed_v$version';
  static bool _isDialogOpen = false;

  /// Show the dialog only if the user hasn't dismissed this version before.
  /// Mandatory / min-supported-version updates always show and cannot be stacked or bypassed.
  static Future<void> show(BuildContext context, AppUpdateInfo updateInfo) async {
    if (_isDialogOpen) return;
    final bool isForced = AppUpdateService.instance.isForceUpdateRequired(updateInfo);
    if (!isForced) {
      final dismissed = await _storage.read(key: _dismissKey(updateInfo.latestVersion));
      if (dismissed == 'true') return;
    }
    if (!context.mounted) return;
    _isDialogOpen = true;
    try {
      return await showDialog(
        context: context,
        barrierDismissible: !isForced,
        builder: (ctx) => AppUpdateDialog(updateInfo: updateInfo),
      );
    } finally {
      _isDialogOpen = false;
    }
  }

  static Future<void> clearDismissed(String version) async {
    await _storage.delete(key: _dismissKey(version));
  }

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  bool _isDownloading = false;
  bool _isRechecking = false;
  double _downloadProgress = 0.0;
  int _totalBytes = 0;
  String? _errorMessage;
  String? _statusText;
  String? _cachedApkPath;
  bool _doNotShowAgain = false;

  bool get _isForceUpdate => AppUpdateService.instance.isForceUpdateRequired(widget.updateInfo);

  @override
  void initState() {
    super.initState();
    AppUpdateService.instance
        .getCachedApkPath(
          targetVersion: widget.updateInfo.latestVersion,
          targetBuild: widget.updateInfo.latestBuild,
          expectedSha256: widget.updateInfo.checksumSha256,
        )
        .then((path) {
      if (mounted && path != null) {
        setState(() {
          _cachedApkPath = path;
          _downloadProgress = 1.0;
          _statusText = tr(
            'Berkas pembaruan v${widget.updateInfo.latestVersion} terverifikasi & siap dipasang.',
            'Update file v${widget.updateInfo.latestVersion} verified & ready to install.',
          );
        });
      }
    });
  }

  Future<void> _startDirectDownloadAndInstall() async {
    if (Platform.isIOS) {
      if (widget.updateInfo.downloadUrl.isNotEmpty) {
        await AppUpdateService.instance.openDownloadUrl(widget.updateInfo.downloadUrl);
      }
      return;
    }

    // Check if target version APK is already cached and SHA-256 verified on disk
    _cachedApkPath ??= await AppUpdateService.instance.getCachedApkPath(
      targetVersion: widget.updateInfo.latestVersion,
      targetBuild: widget.updateInfo.latestBuild,
      expectedSha256: widget.updateInfo.checksumSha256,
    );

    // If APK is already downloaded, try to install directly without re-downloading
    if (_cachedApkPath != null && File(_cachedApkPath!).existsSync()) {
      final storageErr = await AppUpdateService.instance.checkStorageForInstall(_cachedApkPath!);
      if (storageErr != null && mounted) {
        setState(() {
          _isDownloading = false;
          _errorMessage = storageErr;
          _statusText = tr('Penyimpanan HP tidak mencukupi.', 'Insufficient device storage.');
        });
        return;
      }
      final canInstall = await AppUpdateService.instance.canRequestPackageInstalls();
      if (!canInstall && mounted) {
        await AppUpdateService.instance.openInstallPermissionSettings();
        setState(() {
          _isDownloading = false;
          _errorMessage = tr(
            'Silakan aktifkan toggle "Izinkan dari sumber ini" di setelan Android yang terbuka, lalu tekan tombol Pasang kembali.',
            'Please enable "Allow from this source" in the Android settings screen, then tap Install again.',
          );
        });
        return;
      }
      setState(() {
        _isDownloading = false;
        _errorMessage = null;
        _statusText = tr('Membuka installer Android...', 'Opening Android installer...');
      });
      final success = await AppUpdateService.instance.installApk(_cachedApkPath!);
      if (!success && mounted) {
        final stillCanInstall = await AppUpdateService.instance.canRequestPackageInstalls();
        setState(() {
          if (!stillCanInstall) {
            _errorMessage = tr(
              'Izin pemasangan belum aktif. Aktifkan "Izinkan dari sumber ini" di setelan Android.',
              'Install permission is not enabled. Enable "Allow from this source" in Android settings.',
            );
          } else {
            _errorMessage = tr(
              'Gagal membuka installer. Pastikan berkas APK valid atau coba unduh ulang.',
              'Failed to open installer. Ensure the APK file is valid or try downloading again.',
            );
          }
        });
      }
      return;
    }

    setState(() {
      _isDownloading = true;
      _downloadProgress = 0.0;
      _totalBytes = 0;
      _errorMessage = null;
      _statusText = tr('Menghubungi server sekolah...', 'Connecting to school server...');
    });

    // Check permission to install unknown apps on Android 8+
    final canInstall = await AppUpdateService.instance.canRequestPackageInstalls();
    if (!canInstall && mounted) {
      final isDark = AppTheme.isDark(context);
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
          title: Row(
            children: [
              Icon(
                Icons.security_rounded,
                color: isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C),
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('Izin Pemasangan APK', 'APK Install Permission'),
                  style: TextStyle(
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            tr(
              'Untuk memasang pembaruan secara langsung, sistem Android memerlukan izin "Install aplikasi dari sumber tidak dikenal" untuk aplikasi Shiei Kiosk.\n\nBuka setelan sekarang untuk mengaktifkannya?',
              'To install updates directly, Android requires "Install unknown apps" permission for Shiei Kiosk.\n\nOpen settings now to enable it?',
            ),
            style: TextStyle(
              color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
              fontSize: 13,
              height: 1.4,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                tr('Batal', 'Cancel'),
                style: TextStyle(color: isDark ? AppTheme.textMuted : const Color(0xFF64748B)),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryShiei,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () async {
                Navigator.of(ctx).pop(true);
                await AppUpdateService.instance.openInstallPermissionSettings();
              },
              child: Text(tr('Buka Pengaturan', 'Open Settings'), style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );

      if (proceed != true) {
        setState(() {
          _isDownloading = false;
          _statusText = tr('Pemasangan dibatalkan (izin belum diberikan).', 'Installation cancelled (permission not granted).');
        });
        return;
      }
    }

    setState(() {
      _statusText = tr(
        'Mengunduh berkas APK v${widget.updateInfo.latestVersion}...',
        'Downloading APK v${widget.updateInfo.latestVersion}...',
      );
    });

    final apkPath = await AppUpdateService.instance.downloadApk(
      widget.updateInfo.downloadUrl,
      targetVersion: widget.updateInfo.latestVersion,
      targetBuild: widget.updateInfo.latestBuild,
      expectedSha256: widget.updateInfo.checksumSha256,
      expectedSizeHint: widget.updateInfo.fileSize,
      onProgress: (received, total) {
        if (!mounted) return;
        setState(() {
          _totalBytes = total;
          if (total > 0) {
            _downloadProgress = (received / total).clamp(0.0, 1.0);
            final percent = (_downloadProgress * 100).toInt();
            final recMB = (received / (1024 * 1024)).toStringAsFixed(1);
            final totMB = (total / (1024 * 1024)).toStringAsFixed(1);
            _statusText = tr(
              'Mengunduh... $percent% ($recMB MB / $totMB MB)',
              'Downloading... $percent% ($recMB MB / $totMB MB)',
            );
          } else {
            final recMB = (received / (1024 * 1024)).toStringAsFixed(1);
            _statusText = tr('Mengunduh... $recMB MB', 'Downloading... $recMB MB');
          }
        });
      },
    );

    if (!mounted) return;

    if (apkPath != null && apkPath.isNotEmpty) {
      _cachedApkPath = apkPath;
      final storageErr = await AppUpdateService.instance.checkStorageForInstall(apkPath);
      if (storageErr != null && mounted) {
        setState(() {
          _isDownloading = false;
          _downloadProgress = 1.0;
          _errorMessage = storageErr;
          _statusText = tr('Penyimpanan HP tidak mencukupi.', 'Insufficient device storage.');
        });
        return;
      }
      setState(() {
        _isDownloading = false;
        _downloadProgress = 1.0;
        _statusText = tr(
          'Unduhan & verifikasi SHA-256 selesai! Membuka installer Android...',
          'Download & SHA-256 verification complete! Opening Android installer...',
        );
      });

      // Trigger native package installer
      final installTriggered = await AppUpdateService.instance.installApk(apkPath);
      if (!installTriggered && mounted) {
        setState(() {
          _errorMessage = tr(
            'Gagal membuka installer. Silakan aktifkan izin "Izinkan dari sumber ini" di setelan Android, lalu tekan tombol Pasang Pembaruan.',
            'Failed to open installer. Please enable "Allow from this source" in Android settings, then tap Install Update.',
          );
        });
      }
    } else {
      await AppUpdateService.instance.cleanupCachedApks();
      final errMsg = AppUpdateService.instance.lastDownloadError ??
          tr(
            'Gagal mengunduh atau memverifikasi berkas APK. Periksa tautan rilis atau koneksi internet.',
            'Failed to download or verify APK file. Check the release link or internet connection.',
          );
      final isStorageIssue = errMsg.toLowerCase().contains('memori hp') ||
          errMsg.toLowerCase().contains('storage') ||
          errMsg.toLowerCase().contains('space');
      setState(() {
        _isDownloading = false;
        _errorMessage = errMsg;
        _statusText = isStorageIssue
            ? tr('Penyimpanan HP tidak mencukupi.', 'Insufficient device storage.')
            : tr('Unduhan atau verifikasi gagal.', 'Download or verification failed.');
      });
    }
  }

  Future<void> _recheckVersionPolicy() async {
    if (_isRechecking || _isDownloading) return;
    setState(() {
      _isRechecking = true;
      _errorMessage = null;
      _statusText = tr(
        'Memeriksa ulang kebijakan versi dari server...',
        'Rechecking version policy from server...',
      );
    });

    final latest = await AppUpdateService.instance.checkForUpdate();
    if (!mounted) return;

    setState(() => _isRechecking = false);
    if (latest != null && !AppUpdateService.instance.isForceUpdateRequired(latest) && !latest.hasUpdate) {
      Navigator.of(context).pop();
    } else if (latest == null) {
      setState(() {
        _errorMessage = tr(
          'Server belum merespons. Periksa koneksi Wi-Fi sekolah lalu coba lagi.',
          'Server did not respond. Check your school Wi-Fi connection and try again.',
        );
      });
    } else {
      setState(() {
        _statusText = tr(
          'Pembaruan v${latest.latestVersion} masih diwajibkan oleh server.',
          'Update v${latest.latestVersion} is still required by the server.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final updateInfo = widget.updateInfo;
    final isDark = AppTheme.isDark(context);

    return PopScope(
      canPop: !_isForceUpdate && !_isDownloading,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: _isForceUpdate
                  ? AppTheme.dangerRed.withOpacity(isDark ? 0.7 : 0.5)
                  : (isDark ? AppTheme.primaryShiei.withOpacity(0.6) : const Color(0xFFFED7AA)),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: _isForceUpdate
                    ? AppTheme.dangerRed.withOpacity(isDark ? 0.25 : 0.15)
                    : (isDark ? AppTheme.primaryGlow.withOpacity(0.2) : const Color(0xFF0F172A).withOpacity(0.12)),
                blurRadius: 28,
                spreadRadius: 2,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header Banner
              Container(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: _isForceUpdate
                        ? (isDark
                            ? [AppTheme.dangerRed.withOpacity(0.35), const Color(0xFF0F172A)]
                            : [const Color(0xFFFEF2F2), Colors.white])
                        : (isDark
                            ? [AppTheme.primaryShiei.withOpacity(0.35), const Color(0xFF0F172A)]
                            : [const Color(0xFFFFF7ED), Colors.white]),
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(19)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _isForceUpdate
                            ? (isDark ? AppTheme.dangerRed.withOpacity(0.25) : const Color(0xFFFEE2E2))
                            : (isDark ? AppTheme.primaryShiei.withOpacity(0.25) : const Color(0xFFFFEDD5)),
                        border: Border.all(
                          color: _isForceUpdate
                              ? AppTheme.dangerRed
                              : (isDark ? AppTheme.primaryGlow : const Color(0xFFF97316)),
                          width: 1.5,
                        ),
                      ),
                      child: Icon(
                        _isForceUpdate ? Icons.security_rounded : Icons.system_update_alt_rounded,
                        color: _isForceUpdate
                            ? (isDark ? const Color(0xFFFCA5A5) : AppTheme.dangerRed)
                            : (isDark ? AppTheme.primaryGlow : const Color(0xFFEA580C)),
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isForceUpdate
                                ? tr('Pembaruan Keamanan Wajib', 'Mandatory Security Update')
                                : tr('Pembaruan Tersedia', 'Update Available'),
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.bold,
                              color: isDark ? Colors.white : const Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: _isForceUpdate
                                      ? (isDark ? AppTheme.dangerRed.withOpacity(0.3) : const Color(0xFFFEE2E2))
                                      : (isDark ? AppTheme.primaryShiei.withOpacity(0.3) : const Color(0xFFFFEDD5)),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: _isForceUpdate
                                        ? (isDark ? AppTheme.dangerRed.withOpacity(0.6) : const Color(0xFFFCA5A5))
                                        : (isDark ? AppTheme.primaryGlow.withOpacity(0.5) : const Color(0xFFFDBA74)),
                                  ),
                                ),
                                child: Text(
                                  _isForceUpdate
                                      ? '${tr('WAJIB', 'REQUIRED')} v${updateInfo.latestVersion}'
                                      : 'v${updateInfo.latestVersion}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: _isForceUpdate
                                        ? (isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B))
                                        : (isDark ? AppTheme.primaryGlow : const Color(0xFFC2410C)),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                                  ),
                                ),
                                child: Text(
                                  updateInfo.fileSize,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark ? Colors.white70 : const Color(0xFF475569),
                                    fontWeight: FontWeight.w500,
                                  ),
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

              // Content Body
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      updateInfo.releaseTitle,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        'Dirilis pada ${updateInfo.releaseDate}',
                        'Released on ${updateInfo.releaseDate}',
                      ),
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Mandatory Warning Box
                    if (_isForceUpdate) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: isDark ? AppTheme.dangerRed.withOpacity(0.18) : const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isDark ? AppTheme.dangerRed.withOpacity(0.4) : const Color(0xFFFECACA),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.warning_amber_rounded, color: AppTheme.dangerRed, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                tr(
                                  'Pembaruan ini diwajibkan oleh server sekolah untuk menjaga integritas anti-contek. Anda tidak dapat memasuki ruang ujian sebelum memasang pembaruan ini.',
                                  'This update is required by the school server to maintain anti-cheat integrity. You cannot enter an exam room before installing this update.',
                                ),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B),
                                  fontWeight: FontWeight.w600,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // Highlights List
                    Text(
                      tr('Sorotan Pembaruan:', 'Update Highlights:'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white70 : const Color(0xFF334155),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1E293B).withOpacity(0.6)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Column(
                        children: updateInfo.highlights.take(4).map((item) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '• ',
                                  style: TextStyle(
                                    color: isDark ? AppTheme.primaryGlow : const Color(0xFFEA580C),
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    item,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark ? Colors.white : const Color(0xFF334155),
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // In-App Download Progress / Status Bar
                    if (_isDownloading || _downloadProgress > 0) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDark
                                ? AppTheme.primaryShiei.withOpacity(0.5)
                                : const Color(0xFFFED7AA),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _isDownloading
                                      ? tr('Mengunduh APK...', 'Downloading APK...')
                                      : tr('Unduhan Siap', 'Download Ready'),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                                  ),
                                ),
                                Text(
                                  '${(_downloadProgress * 100).toInt()}%',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: isDark ? AppTheme.primaryGlow : const Color(0xFFEA580C),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: _totalBytes > 0 ? _downloadProgress : null,
                                minHeight: 8,
                                backgroundColor: isDark
                                    ? const Color(0xFF0F172A)
                                    : const Color(0xFFE2E8F0),
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  isDark ? AppTheme.primaryGlow : const Color(0xFFEA580C),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _statusText ?? tr('Siap mengunduh pembaruan', 'Ready to download update'),
                              style: TextStyle(
                                fontSize: 10.5,
                                color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],

                    // Error Box
                    if (_errorMessage != null) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppTheme.dangerRed.withOpacity(0.18)
                              : const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isDark
                                ? AppTheme.dangerRed.withOpacity(0.4)
                                : const Color(0xFFFECACA),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.error_outline_rounded, size: 16, color: AppTheme.dangerRed),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _errorMessage!,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: isDark ? Colors.white : const Color(0xFF991B1B),
                                      height: 1.3,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (_errorMessage!.contains('Izin') ||
                                _errorMessage!.contains('setelan') ||
                                _errorMessage!.contains('toggle') ||
                                _errorMessage!.toLowerCase().contains('permission') ||
                                _errorMessage!.toLowerCase().contains('settings')) ...[
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerRight,
                                child: InkWell(
                                  onTap: () => AppUpdateService.instance.openInstallPermissionSettings(),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? AppTheme.primaryShiei.withOpacity(0.3)
                                          : const Color(0xFFFFEDD5),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: isDark
                                            ? AppTheme.primaryGlow.withOpacity(0.5)
                                            : const Color(0xFFFDBA74),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.settings_rounded,
                                          size: 13,
                                          color: isDark ? AppTheme.primaryGlow : const Color(0xFFEA580C),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          tr('Buka Setelan Sekarang', 'Open Settings Now'),
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.bold,
                                            color: isDark ? AppTheme.primaryGlow : const Color(0xFFC2410C),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ] else ...[
                              const SizedBox(height: 10),
                              Wrap(
                                alignment: WrapAlignment.end,
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  if (widget.updateInfo.downloadUrl.isNotEmpty)
                                    InkWell(
                                      onTap: () => AppUpdateService.instance.openDownloadUrl(widget.updateInfo.downloadUrl),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(
                                            color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.open_in_browser_rounded,
                                              size: 13,
                                              color: isDark ? Colors.white70 : const Color(0xFF475569),
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              tr('Buka di Browser', 'Open in Browser'),
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: isDark ? Colors.white : const Color(0xFF334155),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  if (_isForceUpdate)
                                    InkWell(
                                      onTap: _isRechecking ? null : _recheckVersionPolicy,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(
                                            color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.refresh_rounded,
                                              size: 13,
                                              color: isDark ? Colors.white70 : const Color(0xFF475569),
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              _isRechecking
                                                  ? tr('Memeriksa...', 'Checking...')
                                                  : tr('Cek Ulang Status', 'Recheck Status'),
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: isDark ? Colors.white : const Color(0xFF334155),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],

                    // Notice about Direct Install Permission
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 14,
                            color: isDark ? AppTheme.primaryGlow : const Color(0xFFEA580C),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              Platform.isIOS
                                  ? tr(
                                      'Pembaruan aplikasi iOS telah tersedia. Tekan tombol di bawah untuk membuka halaman rilis dan pembaruan resmi.',
                                      'An iOS app update is available. Tap the button below to open the official release and update page.',
                                    )
                                  : tr(
                                      'Pemasangan dilakukan langsung di aplikasi. Jika Android meminta konfirmasi izin, aktifkan "Izinkan dari sumber ini".',
                                      'Installation is performed directly in-app. If Android prompts for permission, enable "Allow from this source".',
                                    ),
                              style: TextStyle(
                                fontSize: 10.5,
                                color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B),
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Action Buttons
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
                child: Column(
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryShiei,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 4,
                      ),
                      onPressed: _isDownloading ? null : _startDirectDownloadAndInstall,
                      icon: _isDownloading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : Icon(Platform.isIOS ? Icons.open_in_new_rounded : Icons.download_rounded, size: 18),
                      label: Text(
                        _isDownloading
                            ? tr('Sedang Mengunduh...', 'Downloading...')
                            : (Platform.isIOS
                                ? tr('Buka Halaman Pembaruan', 'Open Update Page')
                                : (_downloadProgress == 1.0
                                    ? tr('Pasang Pembaruan Ulang', 'Install Update Again')
                                    : tr('Unduh & Pasang Sekarang', 'Download & Install Now'))),
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                      ),
                    ),
                    if (!_isForceUpdate && !_isDownloading) ...[
                      const SizedBox(height: 8),
                      // "Jangan tampilkan lagi" checkbox
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _doNotShowAgain = !_doNotShowAgain),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: Checkbox(
                                  value: _doNotShowAgain,
                                  onChanged: (val) => setState(() => _doNotShowAgain = val ?? false),
                                  activeColor: isDark ? AppTheme.primaryShiei : const Color(0xFFF97316),
                                  side: BorderSide(
                                    color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                                  ),
                                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                tr(
                                  'Jangan ingatkan lagi untuk versi ini',
                                  'Do not remind me again for this version',
                                ),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      TextButton(
                        onPressed: () async {
                          if (_doNotShowAgain) {
                            await AppUpdateDialog._storage.write(
                              key: AppUpdateDialog._dismissKey(updateInfo.latestVersion),
                              value: 'true',
                            );
                          }
                          if (context.mounted) Navigator.of(context).pop();
                        },
                        child: Text(
                          tr('Nanti Saja', 'Later'),
                          style: TextStyle(
                            color: isDark ? AppTheme.textSecondary : const Color(0xFF64748B),
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
}
