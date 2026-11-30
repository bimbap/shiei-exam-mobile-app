import 'package:flutter/material.dart';
import '../../core/i18n/locale_controller.dart';
import '../../shared/theme/app_theme.dart';

/// Structured legal clause entry for SHIEI Exam Pro.
class ProLegalSection {
  final String title;
  final String body;

  const ProLegalSection({
    required this.title,
    required this.body,
  });
}

/// Dedicated Terms of Service & Privacy Policy document viewer for SHIEI Exam Pro.
class LegalDocumentScreen extends StatelessWidget {
  final String title;
  final String subtitle;
  final String effectiveLabel;
  final List<ProLegalSection> sections;
  final IconData icon;
  final Color accentColor;

  const LegalDocumentScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.effectiveLabel,
    required this.sections,
    required this.icon,
    this.accentColor = AppTheme.primaryGlow,
  });

  static List<ProLegalSection> get termsSections => [
    ProLegalSection(
      title: tr(
        '1. Penerimaan Ketentuan & Ruang Lingkup Institusi',
        '1. Acceptance of Terms & Institutional Scope',
      ),
      body: tr(
        'Dengan menggunakan aplikasi SHIEI Exam (Edisi Sekolah/Pro), peserta didik, pengawas, dan administrator sekolah menyetujui seluruh Ketentuan Layanan ini. Aplikasi dioperasikan bersama server ujian milik institusi/sekolah masing-masing.',
        'By using the SHIEI Exam application (School/Pro Edition), students, proctors, and school administrators agree to all of these Terms of Service. The application operates in conjunction with each institution/school\'s own exam server.',
      ),
    ),
    ProLegalSection(
      title: tr(
        '2. Akun Resmi & Penguncian Perangkat (Hardware Binding)',
        '2. Official Accounts & Hardware Binding',
      ),
      body: tr(
        '• Peserta ujian wajib masuk menggunakan akun resmi dan token ujian yang diterbitkan oleh administrator sekolah.\n'
        '• Sistem mengikat akun ke pengidentifikasi perangkat (Hardware Serial Binding) untuk mencegah praktik perjokian atau penggunaan satu akun di beberapa perangkat secara bersamaan.',
        '• Exam participants must sign in using official accounts and exam tokens issued by the school administrator.\n'
        '• The system binds accounts to a device identifier (Hardware Serial Binding) to prevent proxy exam-taking or simultaneous multi-device use of a single account.',
      ),
    ),
    ProLegalSection(
      title: tr(
        '3. Aturan Mode Kiosk & Pengawasan Real-Time',
        '3. Kiosk Mode Rules & Real-Time Proctoring',
      ),
      body: tr(
        '• Selama ujian berlangsung, perangkat dikunci dalam mode layar penuh/tersemat (Screen Pinning / Guided Access), anti-tangkapan layar, pencegahan jendela mengambang, dan kunci orientasi.\n'
        '• Peringatan panggilan masuk ditangani sesuai kebijakan pengawas dan log sesi ujian.',
        '• During an exam, the device is locked in fullscreen/pinned mode (Screen Pinning / Guided Access), with anti-screenshot, floating-window prevention, and orientation lock.\n'
        '• Incoming call alerts are handled according to proctor policy and exam session logs.',
      ),
    ),
    ProLegalSection(
      title: tr(
        '4. Pelanggaran Integritas & Pelaporan ke Pengawas',
        '4. Integrity Violations & Proctor Reporting',
      ),
      body: tr(
        '• Upaya berpindah aplikasi, membuka split-screen, menghubungkan layar eksternal, mengaktifkan Bluetooth terlarang, melepas penyematan layar, atau mencoba mengambil tangkapan layar akan langsung mengunci/mereset sesi.\n'
        '• Insiden pelanggaran dicatat otomatis dan dikirim secara real-time ke server sekolah untuk ditindaklanjuti oleh pengawas atau panitia ujian.',
        '• Attempting to switch apps, open split-screen, connect an external display, enable prohibited Bluetooth, unpin the screen, or take a screenshot will immediately lock/reset the session.\n'
        '• Violation incidents are automatically recorded and sent in real-time to the school server for follow-up by proctors or the exam committee.',
      ),
    ),
    ProLegalSection(
      title: tr(
        '5. Keabsahan Lisensi & Larangan Modifikasi Aplikasi',
        '5. License Validity & Prohibition of App Modification',
      ),
      body: tr(
        'Dilarang keras melakukan pembongkaran kode (reverse engineering), modifikasi paket APK/IPA, hooking runtime (Frida/Xposed), pemalsuan lisensi sekolah, atau menyebarkan ulang biner yang telah diubah tanpa izin tertulis.',
        'Reverse engineering, modifying APK/IPA packages, runtime hooking (Frida/Xposed), forging school licenses, or redistributing altered binaries without written permission is strictly prohibited.',
      ),
    ),
    ProLegalSection(
      title: tr(
        '6. Pengelolaan Server Sekolah & Koneksi Lokal',
        '6. School Server Management & Local Connectivity',
      ),
      body: tr(
        'Ketersediaan soal, nilai akhir, jadwal sesi, dan keandalan jaringan LAN/internet sekolah dikelola sepenuhnya oleh administrator IT atau panitia ujian di institusi penyelenggara.',
        'Question availability, final grades, session schedules, and school LAN/internet reliability are managed entirely by the IT administrator or exam committee of the hosting institution.',
      ),
    ),
    ProLegalSection(
      title: tr(
        '7. Hak Kekayaan Intelektual',
        '7. Intellectual Property Rights',
      ),
      body: tr(
        'Nama merek "Project SHIEI", "SHIEI Exam", desain antarmuka, serta seluruh perangkat lunak klien maupun panelnya dilindungi hak kekayaan intelektual pengembang.',
        'The brand names "Project SHIEI", "SHIEI Exam", UI design, and all client and panel software are protected by the developer\'s intellectual property rights.',
      ),
    ),
    ProLegalSection(
      title: tr(
        '8. Batasan Tanggung Jawab & Pembaruan',
        '8. Limitation of Liability & Updates',
      ),
      body: tr(
        'Pengembang tidak bertanggung jawab atas gangguan perangkat pengguna, daya baterai habis, atau kesalahan konfigurasi server lokal sekolah. Ketentuan ini dapat diperbarui mengikuti rilis aplikasi terbaru di shiei.hexadev.my.id.',
        'The developer is not responsible for user device malfunctions, depleted batteries, or local school server misconfigurations. These terms may be updated with new application releases at shiei.hexadev.my.id.',
      ),
    ),
  ];

  static List<ProLegalSection> get privacySections => [
    ProLegalSection(
      title: tr(
        '1. Pengelola Data & Peran Server Sekolah (Self-Hosted)',
        '1. Data Controller & Self-Hosted School Server',
      ),
      body: tr(
        'SHIEI Exam Pro bekerja terhubung langsung ke server ujian mandiri yang dikelola oleh sekolah/institusi Anda. Seluruh data peserta, nilai, dan log pengawasan berada di infrastruktur sekolah penyelenggara.',
        'SHIEI Exam Pro connects directly to a self-hosted exam server managed by your school/institution. All participant data, scores, and proctoring logs reside on the hosting school\'s infrastructure.',
      ),
    ),
    ProLegalSection(
      title: tr(
        '2. Data Identitas & Verifikasi Perangkat yang Diproses',
        '2. Identity & Device Verification Data Processed',
      ),
      body: tr(
        '• Kredensial login siswa, status sesi ujian, serta ID serial perangkat diproses untuk otentikasi ujian dan pencegahan joki.\n'
        '• Informasi tipe perangkat, model hardware, dan status kesiapan keamanan ditampilkan di layar Pengaturan dan diperiksa saat diagnostik pra-ujian.',
        '• Student login credentials, exam session status, and device serial IDs are processed for exam authentication and anti-proxy protection.\n'
        '• Device type, hardware model, and security readiness status are shown in Settings and verified during pre-exam diagnostics.',
      ),
    ),
    ProLegalSection(
      title: tr(
        '3. Transparansi Izin Perangkat',
        '3. Device Permission Transparency',
      ),
      body: tr(
        '• Kamera (CAMERA): Hanya dipakai saat memindai kode QR konfigurasi/ujian sekolah secara real-time tanpa menyimpan rekaman foto/video.\n'
        '• Jaringan & Status Telepon: Digunakan untuk koneksi ke server sekolah, sinkronisasi waktu ujian, dan mendeteksi panggilan telepon aktif demi pencegahan joki suara.\n'
        '• Audio, Bluetooth & Wake Lock: Menjaga layar tetap aktif saat ujian, memverifikasi perangkat nirkabel nonaktif, dan memutar sirene peringatan bila terjadi pelanggaran.',
        '• Camera (CAMERA): Used solely to scan school configuration/exam QR codes in real-time without saving photos or videos.\n'
        '• Network & Phone State: Used to connect to the school server, sync exam time, and detect active phone calls to prevent voice-call cheating.\n'
        '• Audio, Bluetooth & Wake Lock: Keeps the screen awake during exams, verifies wireless devices are off, and sounds an alert siren upon violations.',
      ),
    ),
    ProLegalSection(
      title: tr(
        '4. Tanpa Iklan & Tanpa Pelacakan Perilaku Komersial',
        '4. No Ads & No Commercial Behavioral Tracking',
      ),
      body: tr(
        'Aplikasi ini bebas SDK iklan pihak ketiga, tidak menjual data siswa, tidak melacak lokasi GPS di luar kebutuhan ujian, serta tidak mengumpulkan daftar kontak atau pesan pribadi.',
        'This app contains no third-party ad SDKs, does not sell student data, does not track GPS location outside exam needs, and does not collect personal contacts or messages.',
      ),
    ),
    ProLegalSection(
      title: tr(
        '5. Penyimpanan Sesi & Pembersihan Browser Ujian',
        '5. Session Storage & Exam Browser Cleanup',
      ),
      body: tr(
        'Token otentikasi disimpan menggunakan penyimpanan aman terenkripsi di perangkat, sementara cache dan cookies peramban soal dibersihkan otomatis saat sesi berakhir atau dihentikan.',
        'Authentication tokens are stored in encrypted device storage, while exam browser cache and cookies are cleared automatically when a session ends or is terminated.',
      ),
    ),
    ProLegalSection(
      title: tr(
        '6. Retensi Data & Permintaan Penghapusan',
        '6. Data Retention & Deletion Requests',
      ),
      body: tr(
        'Kebijakan retensi dan penghapusan data siswa pada server ujian mengikuti ketentuan tata kelola data institusi/sekolah masing-masing. Untuk data preferensi lokal aplikasi, penghapusan permanen terjadi saat logout/uninstall.',
        'Retention and deletion policies for student data on the exam server follow each institution/school\'s data governance policy. Local app preferences are permanently deleted upon logout or uninstall.',
      ),
    ),
    ProLegalSection(
      title: tr(
        '7. Perlindungan Privasi Pelajar & Keamanan Transmisi',
        '7. Student Privacy Protection & Transmission Security',
      ),
      body: tr(
        'Pertukaran token dan laporan pengawasan antara aplikasi klien dan server sekolah menggunakan validasi integritas sesi untuk menjaga kerahasiaan data peserta didik.',
        'Token exchanges and proctoring reports between the client app and school server use session integrity validation to protect student data confidentiality.',
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final bg = isDark ? AppTheme.backgroundDark : AppTheme.backgroundLight;
    final cardBg = isDark ? AppTheme.surfaceDark : Colors.white;
    final innerBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final bodyColor = isDark ? AppTheme.textSecondary : const Color(0xFF475569);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        centerTitle: true,
        title: Text(title),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: accentColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: accentColor.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Icon(icon, color: accentColor, size: 22),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  color: titleColor,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                subtitle,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: bodyColor,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: innerBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: border),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.verified_outlined,
                            size: 14,
                            color: accentColor,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              effectiveLabel,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: bodyColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ...sections.map(
                (section) => Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        section.title,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: titleColor,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        section.body,
                        style: TextStyle(
                          fontSize: 12.8,
                          height: 1.55,
                          color: bodyColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
