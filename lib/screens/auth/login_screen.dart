import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/admin_session.dart';
import '../../services/user_service.dart';
import '../admin/admin_dashboard_screen.dart';
import '../home/home_screen.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  static const _rememberLoginKey = 'remember_login';
  static const _brand = Color(0xFF4358B8);

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _rememberMe = true;
  bool _checkingSession = true;
  String? _busyAction;
  Future<void>? _googleInitialization;

  bool get _isBusy => _busyAction != null;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  /// Membaca pilihan "Ingat saya" dan, jika sudah ada sesi login,
  /// langsung mengarahkan ke dashboard sesuai role (admin / mahasiswa).
  Future<void> _restoreSession() async {
    var remember = true;
    try {
      final preferences = await SharedPreferences.getInstance();
      remember = preferences.getBool(_rememberLoginKey) ?? true;
    } catch (_) {
      // Pilihan bawaan tetap aktif jika penyimpanan lokal tidak tersedia.
    }

    if (mounted) setState(() => _rememberMe = remember);

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) setState(() => _checkingSession = false);
      return;
    }

    // Pengguna tidak ingin diingat: hapus sesi lama, tampilkan form login.
    if (!remember) {
      try {
        await FirebaseAuth.instance.signOut();
      } catch (_) {}
      if (mounted) setState(() => _checkingSession = false);
      return;
    }

    try {
      final opened = await _openDestination(user, showErrors: false);
      if (!opened && mounted) setState(() => _checkingSession = false);
    } catch (_) {
      if (mounted) setState(() => _checkingSession = false);
    }
  }

  /// Menentukan role akun lalu membuka halaman yang sesuai.
  /// Mengembalikan true jika navigasi berhasil dilakukan.
  Future<bool> _openDestination(User user, {bool showErrors = true}) async {
    // Akun Google/Apple yang baru pertama masuk juga mendapat profil
    // mahasiswa dasar. Profil admin yang sudah ada tetap mempertahankan role.
    await UserService.ensureUserDocument(user);

    final profile = await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .get();
    final data = profile.data();
    final role = (data?['role'] ?? '').toString().trim().toLowerCase();
    final isAdmin = role == 'admin' || data?['isAdmin'] == true;

    if (!mounted) return false;

    final Widget destination;
    if (isAdmin) {
      destination = const AdminDashboardScreen();
    } else if (role == 'mahasiswa') {
      destination = const HomeScreen();
    } else {
      AdminSession.clear();
      await FirebaseAuth.instance.signOut();
      if (showErrors) {
        _showMessage('Role akun tidak dikenali. Hubungi admin kampus.');
      }
      return false;
    }

    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => destination),
      (route) => false,
    );
    return true;
  }

  Future<void> _loginWithEmail() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    if (email.isEmpty || password.isEmpty) {
      _showMessage('Isi email dan kata sandi terlebih dahulu.');
      return;
    }

    // Simpan sementara (memori saja) untuk login otomatis panel admin web.
    AdminSession.set(email, password);

    await _runSignIn(
      'email',
      () => FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      ),
    );
  }

  Future<UserCredential> _googleCredential() async {
    if (kIsWeb) {
      return FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider());
    }

    await (_googleInitialization ??= GoogleSignIn.instance.initialize());
    final googleUser = await GoogleSignIn.instance.authenticate();
    final googleAuth = googleUser.authentication;
    final idToken = googleAuth.idToken;
    if (idToken == null) {
      throw FirebaseAuthException(
        code: 'missing-google-token',
        message: 'Token Google tidak tersedia. Periksa konfigurasi Firebase.',
      );
    }

    final credential = GoogleAuthProvider.credential(idToken: idToken);
    return FirebaseAuth.instance.signInWithCredential(credential);
  }

  Future<UserCredential> _appleCredential() async {
    final provider = AppleAuthProvider()
      ..addScope('email')
      ..addScope('name');
    if (kIsWeb) {
      return FirebaseAuth.instance.signInWithPopup(provider);
    }
    return FirebaseAuth.instance.signInWithProvider(provider);
  }

  Future<void> _runSignIn(
    String action,
    Future<UserCredential> Function() signIn,
  ) async {
    if (_isBusy) return;
    setState(() => _busyAction = action);

    try {
      final credential = await signIn();
      final user = credential.user;
      if (user == null) {
        throw FirebaseAuthException(
          code: 'missing-user',
          message: 'Akun tidak ditemukan setelah login.',
        );
      }

      final preferences = await SharedPreferences.getInstance();
      await preferences.setBool(_rememberLoginKey, _rememberMe);

      // Admin langsung ke dashboard admin, mahasiswa ke beranda.
      await _openDestination(user);
    } on FirebaseAuthException catch (error) {
      AdminSession.clear();
      _showMessage(_authErrorMessage(error));
    } catch (error) {
      AdminSession.clear();
      _showMessage(_generalErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _showPasswordResetDialog() async {
    final controller = TextEditingController(
      text: _emailController.text.trim(),
    );
    final email = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Atur ulang kata sandi'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Masukkan email akunmu. Kami akan mengirim tautan untuk membuat kata sandi baru.',
            ),
            const SizedBox(height: 18),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Email',
                prefixIcon: Icon(Icons.email_outlined),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Kirim tautan'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (email == null || email.isEmpty || !mounted) return;
    setState(() => _busyAction = 'reset');
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      _showMessage(
        'Jika email terdaftar, tautan pemulihan akan dikirim ke $email.',
      );
    } on FirebaseAuthException catch (error) {
      _showMessage(_authErrorMessage(error));
    } catch (_) {
      _showMessage('Tautan belum dapat dikirim. Periksa koneksi internet.');
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  String _authErrorMessage(FirebaseAuthException error) => switch (error.code) {
    'user-not-found' => 'Email belum terdaftar.',
    'wrong-password' || 'invalid-credential' => 'Email atau kata sandi salah.',
    'invalid-email' => 'Format email belum benar.',
    'user-disabled' => 'Akun ini sedang dinonaktifkan.',
    'network-request-failed' => 'Periksa koneksi internet lalu coba lagi.',
    'too-many-requests' => 'Terlalu banyak percobaan. Coba lagi nanti.',
    'operation-not-allowed' =>
      'Metode login ini belum diaktifkan di Firebase Authentication.',
    'account-exists-with-different-credential' =>
      'Email ini sudah terhubung ke metode login lain. Gunakan metode sebelumnya.',
    'missing-google-token' => error.message ?? 'Token Google tidak tersedia.',
    _ => error.message ?? 'Login gagal. Coba lagi.',
  };

  String _generalErrorMessage(Object error) {
    final message = error.toString().toLowerCase();
    if (message.contains('cancel')) return 'Proses login dibatalkan.';
    if (message.contains('permission-denied')) {
      return 'Tidak dapat membaca profil akun. Periksa akses Firestore.';
    }
    if (message.contains('network')) {
      return 'Periksa koneksi internet lalu coba lagi.';
    }
    return 'Login belum berhasil. Periksa konfigurasi provider Firebase.';
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(18, 0, 18, 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      );
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData icon,
    Widget? suffixIcon,
  }) => InputDecoration(
    hintText: hint,
    prefixIcon: Icon(icon, color: const Color(0xFF8791A6), size: 20),
    suffixIcon: suffixIcon,
    filled: true,
    fillColor: const Color(0xFFF7F8FC),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(15),
      borderSide: BorderSide.none,
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(15),
      borderSide: const BorderSide(color: Color(0xFFE8EAF1)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(15),
      borderSide: const BorderSide(color: _brand, width: 1.5),
    ),
  );

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Saat memeriksa sesi, tampilkan loading agar form login tidak berkedip.
    if (_checkingSession) {
      return const Scaffold(
        backgroundColor: Color(0xFFF7F8FC),
        body: Center(child: CircularProgressIndicator(color: _brand)),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FC),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Image.asset(
                      'assets/branding/campuslost_logo.png',
                      width: 226,
                      height: 112,
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(height: 15),
                  const Text(
                    'Selamat datang kembali',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFF17233E),
                      fontSize: 25,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                    ),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'Masuk untuk membantu barang menemukan jalan pulang.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFF7B8497),
                      fontSize: 14,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 26),
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: const Color(0xFFEEF0F5)),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x0D1B2B59),
                          blurRadius: 28,
                          offset: Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Email',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF303B54),
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _emailController,
                          enabled: !_isBusy,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.email],
                          decoration: _inputDecoration(
                            hint: 'nama@email.com',
                            icon: Icons.mail_outline_rounded,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Kata sandi',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF303B54),
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: _isBusy
                                  ? null
                                  : _showPasswordResetDialog,
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 2,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: const Text(
                                'Lupa kata sandi?',
                                style: TextStyle(
                                  color: _brand,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _passwordController,
                          enabled: !_isBusy,
                          obscureText: _obscurePassword,
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.password],
                          onSubmitted: (_) => _loginWithEmail(),
                          decoration: _inputDecoration(
                            hint: 'Masukkan kata sandi',
                            icon: Icons.lock_outline_rounded,
                            suffixIcon: IconButton(
                              tooltip: _obscurePassword
                                  ? 'Tampilkan kata sandi'
                                  : 'Sembunyikan kata sandi',
                              onPressed: _isBusy
                                  ? null
                                  : () => setState(
                                      () =>
                                          _obscurePassword = !_obscurePassword,
                                    ),
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                color: const Color(0xFF8791A6),
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        CheckboxListTile(
                          value: _rememberMe,
                          onChanged: _isBusy
                              ? null
                              : (value) => setState(
                                  () => _rememberMe = value ?? false,
                                ),
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          dense: true,
                          visualDensity: const VisualDensity(
                            horizontal: -4,
                            vertical: -3,
                          ),
                          activeColor: _brand,
                          title: const Text(
                            'Ingat saya di perangkat ini',
                            style: TextStyle(
                              color: Color(0xFF667188),
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 54,
                          child: FilledButton(
                            onPressed: _isBusy ? null : _loginWithEmail,
                            style: FilledButton.styleFrom(
                              backgroundColor: _brand,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(15),
                              ),
                            ),
                            child: _busyAction == 'email'
                                ? const SizedBox(
                                    width: 21,
                                    height: 21,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        'Masuk',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      SizedBox(width: 9),
                                      Icon(
                                        Icons.arrow_forward_rounded,
                                        size: 19,
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                        const SizedBox(height: 21),
                        const _OrDivider(),
                        const SizedBox(height: 17),
                        Row(
                          children: [
                            Expanded(
                              child: _SocialSignInButton(
                                label: 'Google',
                                leading: const Text(
                                  'G',
                                  style: TextStyle(
                                    color: Color(0xFF4285F4),
                                    fontSize: 21,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                isLoading: _busyAction == 'google',
                                enabled: !_isBusy,
                                onPressed: () =>
                                    _runSignIn('google', _googleCredential),
                              ),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: _SocialSignInButton(
                                label: 'Apple',
                                leading: const Icon(
                                  Icons.phone_iphone,
                                  size: 21,
                                  color: Color(0xFF202536),
                                ),
                                isLoading: _busyAction == 'apple',
                                enabled: !_isBusy,
                                onPressed: () =>
                                    _runSignIn('apple', _appleCredential),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text(
                        'Belum punya akun?',
                        style: TextStyle(
                          color: Color(0xFF727D91),
                          fontSize: 14,
                        ),
                      ),
                      TextButton(
                        onPressed: _isBusy
                            ? null
                            : () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const RegisterScreen(),
                                ),
                              ),
                        child: const Text(
                          'Daftar',
                          style: TextStyle(
                            color: _brand,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Dengan melanjutkan, kamu menyetujui aturan penggunaan CampusLost.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFFA0A8B7), fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) => const Row(
    children: [
      Expanded(child: Divider(color: Color(0xFFE9EBF1), height: 1)),
      Padding(
        padding: EdgeInsets.symmetric(horizontal: 12),
        child: Text(
          'atau masuk dengan',
          style: TextStyle(color: Color(0xFF9AA2B1), fontSize: 11),
        ),
      ),
      Expanded(child: Divider(color: Color(0xFFE9EBF1), height: 1)),
    ],
  );
}

class _SocialSignInButton extends StatelessWidget {
  const _SocialSignInButton({
    required this.label,
    required this.leading,
    required this.isLoading,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final Widget leading;
  final bool isLoading;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: OutlinedButton(
      onPressed: enabled ? onPressed : null,
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFF30394E),
        side: const BorderSide(color: Color(0xFFE5E8EF)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        padding: const EdgeInsets.symmetric(horizontal: 10),
      ),
      child: isLoading
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                leading,
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
    ),
  );
}
