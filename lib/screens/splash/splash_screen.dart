import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../auth/login_screen.dart';
import '../home/home_screen.dart';
import '../admin/admin_dashboard_screen.dart';
import '../../services/user_service.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _logoFade;
  late final Animation<double> _logoScale;
  late final Animation<double> _titleFade;
  late final Animation<Offset> _titleSlide;
  late final Animation<double> _taglineFade;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    _logoFade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, 0.68, curve: Curves.easeOut),
    );
    _logoScale = Tween<double>(begin: 0.82, end: 1).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0, 0.82, curve: Curves.easeOutBack),
      ),
    );
    _titleFade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.32, 0.78, curve: Curves.easeIn),
    );
    _titleSlide = Tween<Offset>(begin: const Offset(0, 0.22), end: Offset.zero)
        .animate(
          CurvedAnimation(
            parent: _controller,
            curve: const Interval(0.32, 0.82, curve: Curves.easeOutCubic),
          ),
        );
    _taglineFade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.62, 1, curve: Curves.easeIn),
    );
    _controller.forward();

    Future<void>.delayed(const Duration(milliseconds: 2900), _openNextScreen);
  }

  Future<void> _openNextScreen() async {
    Widget destination = const LoginScreen();
    final user = FirebaseAuth.instance.currentUser;

    if (user != null) {
      try {
        await UserService.ensureUserDocument(user);
        final profile = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get();
        final role = (profile.data()?['role'] ?? '')
            .toString()
            .trim()
            .toLowerCase();

        if (role == 'admin') {
          destination = const AdminDashboardScreen();
        } else if (role == 'mahasiswa') {
          destination = const HomeScreen();
        } else {
          await FirebaseAuth.instance.signOut();
        }
      } catch (_) {
        await FirebaseAuth.instance.signOut();
      }
    }

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => destination),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF8F9FD),
    body: Stack(
      children: [
        Positioned(
          top: -100,
          right: -95,
          child: _GlowCircle(size: 260, color: const Color(0x184358B8)),
        ),
        Positioned(
          bottom: -125,
          left: -105,
          child: _GlowCircle(size: 300, color: const Color(0x1634A853)),
        ),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FadeTransition(
                  opacity: _logoFade,
                  child: ScaleTransition(
                    scale: _logoScale,
                    child: Container(
                      width: 186,
                      height: 186,
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: const Color(
                              0xFF4358B8,
                            ).withValues(alpha: 0.16),
                            blurRadius: 38,
                            offset: const Offset(0, 18),
                          ),
                          const BoxShadow(
                            color: Color(0x1034A853),
                            blurRadius: 10,
                            offset: Offset(0, 3),
                          ),
                        ],
                      ),
                      child: ClipOval(
                        child: Image.asset(
                          'assets/branding/campuslost_mark.png',
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 30),
                FadeTransition(
                  opacity: _titleFade,
                  child: SlideTransition(
                    position: _titleSlide,
                    child: const Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'Campus',
                            style: TextStyle(color: Color(0xFF173B8F)),
                          ),
                          TextSpan(
                            text: 'Lost',
                            style: TextStyle(color: Color(0xFF26964A)),
                          ),
                        ],
                      ),
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.1,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 9),
                FadeTransition(
                  opacity: _taglineFade,
                  child: const Text(
                    'Lost & Found Kampus',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.25,
                      color: Color(0xFF7A8497),
                    ),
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

class _GlowCircle extends StatelessWidget {
  const _GlowCircle({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}
