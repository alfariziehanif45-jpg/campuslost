/// Menyimpan kredensial login email hanya di memori (tidak ditulis ke disk)
/// supaya panel admin web bisa masuk otomatis tanpa login kedua.
class AdminSession {
  static String? _email;
  static String? _password;

  static bool get hasCredentials =>
      (_email?.isNotEmpty ?? false) && (_password?.isNotEmpty ?? false);

  static String get email => _email ?? '';
  static String get password => _password ?? '';

  static void set(String email, String password) {
    _email = email;
    _password = password;
  }

  static void clear() {
    _email = null;
    _password = null;
  }
}
