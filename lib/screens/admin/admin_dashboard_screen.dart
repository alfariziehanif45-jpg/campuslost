import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../services/admin_session.dart';
import '../auth/login_screen.dart';
// Android/iOS -> server lokal (dart:io). Web -> stub (tanpa dart:io).
import 'admin_server_stub.dart' if (dart.library.io) 'admin_server_io.dart';
import 'admin_claims_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  late final WebViewController _controller;
  int _progress = 0;
  String? _loadError;

  bool _showVerifyButton = false;
  Timer? _checkLoginTimer;

  bool _autoLoginTried = false; // login otomatis hanya dicoba sekali
  bool _wasLoggedIn = false; // pernah berhasil masuk ke dashboard web
  int _loginPageSeen = 0; // hitung berapa kali form login muncul lagi
  bool _loggingOut = false;

  @override
  void initState() {
    super.initState();

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFF7F8FC))
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (mounted) setState(() => _progress = progress);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _progress = 100);

            // Cegah zoom & paksa lebar 100%
            _controller.runJavaScript("""
              var meta = document.querySelector('meta[name="viewport"]');
              if (meta) {
                meta.setAttribute('content', 'width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no');
              }
              document.body.style.zoom = "1.0";
              document.body.style.width = "100vw";
              document.documentElement.style.width = "100vw";
              document.documentElement.style.overflowX = "hidden";
            """);
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && mounted) {
              setState(() => _loadError = error.description);
            }
          },
        ),
      );

    _loadDashboard();
    _startCheckingLoginStatus();
  }

  /// Memantau halaman web:
  /// - Form login muncul + ada kredensial -> isi & kirim otomatis (login 1x).
  /// - Sudah pernah masuk lalu form login muncul lagi -> admin menekan
  ///   logout di web, maka keluar juga dari aplikasi ke halaman login utama.
  void _startCheckingLoginStatus() {
    _checkLoginTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (_loadError != null || _loggingOut) return;
      try {
        final result = await _controller.runJavaScriptReturningResult(
          "document.querySelector('input[type=\"password\"]') !== null;",
        );
        final isLoginPage = result.toString().toLowerCase() == 'true';
        if (!mounted) return;

        if (isLoginPage) {
          if (_showVerifyButton) setState(() => _showVerifyButton = false);

          if (_wasLoggedIn) {
            // Dua kali berturut-turut agar tidak salah deteksi saat loading.
            _loginPageSeen++;
            if (_loginPageSeen >= 2) await _logout();
            return;
          }

          if (!_autoLoginTried && AdminSession.hasCredentials) {
            _autoLoginTried = true;
            await _autoFillLogin();
          }
        } else {
          _loginPageSeen = 0;
          _wasLoggedIn = true;
          if (!_showVerifyButton) setState(() => _showVerifyButton = true);
        }
      } catch (_) {
        // Abaikan error jika WebView belum siap sepenuhnya.
      }
    });
  }

  /// Mengisi form login di panel web dengan email & kata sandi yang sama,
  /// lalu menekan tombol masuk.
  Future<void> _autoFillLogin() async {
    final email = jsonEncode(AdminSession.email);
    final password = jsonEncode(AdminSession.password);
    await _controller.runJavaScript("""
      (function() {
        function setValue(el, value) {
          var setter = Object.getOwnPropertyDescriptor(
            window.HTMLInputElement.prototype, 'value').set;
          setter.call(el, value);
          el.dispatchEvent(new Event('input', { bubbles: true }));
          el.dispatchEvent(new Event('change', { bubbles: true }));
        }
        var pass = document.querySelector('input[type="password"]');
        if (!pass) return;
        var form = pass.closest('form') || document;
        var emailInput =
          form.querySelector('input[type="email"]') ||
          form.querySelector('input[name*="mail" i]') ||
          form.querySelector('input[type="text"]');
        if (emailInput) setValue(emailInput, $email);
        setValue(pass, $password);
        setTimeout(function() {
          var btn = form.querySelector('button[type="submit"]') ||
                    form.querySelector('button');
          if (btn) { btn.click(); }
          else if (form.requestSubmit) { form.requestSubmit(); }
        }, 300);
      })();
    """);
  }

  /// Keluar total: bersihkan sesi web, sign out Firebase, kembali ke login.
  Future<void> _logout() async {
    if (_loggingOut) return;
    _loggingOut = true;
    _checkLoginTimer?.cancel();

    try {
      await _controller.runJavaScript("""
        try {
          localStorage.clear();
          sessionStorage.clear();
          indexedDB.deleteDatabase('firebaseLocalStorageDb');
        } catch (e) {}
      """);
      await _controller.clearLocalStorage();
      await _controller.clearCache();
      await WebViewCookieManager().clearCookies();
    } catch (_) {}

    AdminSession.clear();
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}

    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  Future<void> _confirmLogout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Keluar dari panel admin?'),
        content: const Text('Kamu akan kembali ke halaman login.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (ok == true) await _logout();
  }

  Future<void> _loadDashboard() async {
    try {
      final url = await startAdminServer();
      await _controller.loadRequest(Uri.parse(url));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error is StateError ? error.message : error.toString();
      });
    }
  }

  @override
  void dispose() {
    _checkLoginTimer?.cancel();
    stopAdminServer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FC),
      appBar: AppBar(
        title: const Text('Panel Admin'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF26345F),
        elevation: 0,
        actions: [
          if (_showVerifyButton)
            TextButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const AdminClaimsScreen(),
                  ),
                );
              },
              icon: const Icon(
                Icons.fact_check_outlined,
                color: Color(0xFF4358B8),
                size: 20,
              ),
              label: const Text(
                'Verifikasi Klaim',
                style: TextStyle(
                  color: Color(0xFF4358B8),
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          IconButton(
            tooltip: 'Keluar',
            onPressed: _confirmLogout,
            icon: const Icon(Icons.logout_rounded, color: Color(0xFFD64545)),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Stack(
        children: [
          if (_loadError == null)
            Positioned.fill(child: WebViewWidget(controller: _controller))
          else
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.wifi_off, size: 42, color: Colors.grey),
                    const SizedBox(height: 12),
                    const Text(
                      'Panel admin tidak dapat dibuka.',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Text(_loadError!, textAlign: TextAlign.center),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: () {
                        setState(() {
                          _loadError = null;
                          _progress = 0;
                        });
                        _loadDashboard();
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            ),
          if (_loadError == null && _progress < 100)
            Align(
              alignment: Alignment.topCenter,
              child: LinearProgressIndicator(
                value: _progress == 0 ? null : _progress / 100,
                color: const Color(0xFF4358B8),
                backgroundColor: const Color(0xFFE7E9F4),
                minHeight: 2,
              ),
            ),
        ],
      ),
    );
  }
}
