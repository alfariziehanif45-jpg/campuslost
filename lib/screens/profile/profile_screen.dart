import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../auth/login_screen.dart';
import '../claim/approved_items_screen.dart';
import '../report/my_reports_screen.dart';
import 'package:campuslost/services/user_service.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _creatingDoc = false;
  bool _createFailed = false;

  // ==========================================
  // LOGOUT
  // ==========================================

  Future<void> logout(BuildContext context) async {
    await FirebaseAuth.instance.signOut();

    if (!context.mounted) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  // ==========================================
  // BUAT DOKUMEN PROFIL JIKA BELUM ADA
  // ==========================================

  Future<void> _createProfileDoc(User user) async {
    if (_creatingDoc) return;

    setState(() {
      _creatingDoc = true;
      _createFailed = false;
    });

    try {
      await UserService.ensureUserDocument(user);
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _creatingDoc = false;
        _createFailed = true;
      });

      return;
    }

    if (mounted) {
      setState(() {
        _creatingDoc = false;
      });
    }
  }

  // ==========================================
  // HELPER
  // ==========================================

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<bool> _confirm(String title, String message) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    return res ?? false;
  }

  /// Ubah label menjadi key aman untuk Firestore (tanpa titik / spasi / simbol).
  String _keyFromLabel(String label) {
    final k = label
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return k.isEmpty ? 'field_${DateTime.now().millisecondsSinceEpoch}' : k;
  }

  // ==========================================
  // UPDATE: EDIT DATA UTAMA PROFIL
  // ==========================================

  Future<void> _editProfile(User user, Map<String, dynamic> data) async {
    final result = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _EditProfileSheet(
        name: data['name']?.toString() ?? '',
        nim: data['nim']?.toString() ?? '',
        fakultas: (data['fakultas'] ?? data['faculty'])?.toString() ?? '',
        prodi: data['prodi']?.toString() ?? '',
      ),
    );

    if (result == null) return;

    try {
      await UserService.userDoc(user.uid).update({
        'name': result['name'],
        'nim': result['nim']!.isEmpty ? FieldValue.delete() : result['nim'],
        'fakultas': result['fakultas']!.isEmpty
            ? FieldValue.delete()
            : result['fakultas'],
        'prodi': result['prodi']!.isEmpty
            ? FieldValue.delete()
            : result['prodi'],
        'updated_at': FieldValue.serverTimestamp(),
      });
      _snack('Profil berhasil diperbarui');
    } catch (e) {
      _snack('Gagal memperbarui profil: $e');
    }
  }

  // ==========================================
  // DELETE: HAPUS SATU FIELD DATA UTAMA
  // ==========================================

  Future<void> _deleteMainField(
    User user,
    String title,
    List<String> keys,
  ) async {
    final ok = await _confirm('Hapus $title?', 'Data $title akan dikosongkan.');
    if (!ok) return;

    try {
      await UserService.userDoc(user.uid).update({
        for (final k in keys) k: FieldValue.delete(),
        'updated_at': FieldValue.serverTimestamp(),
      });
      _snack('$title dihapus');
    } catch (e) {
      _snack('Gagal menghapus: $e');
    }
  }

  // ==========================================
  // CREATE / UPDATE: DATA TAMBAHAN (CUSTOM FIELD)
  // ==========================================

  Future<void> _addOrEditExtra(
    User user, {
    String? key,
    String? label,
    String? value,
  }) async {
    final isEdit = key != null;

    final result = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ExtraFieldSheet(
        isEdit: isEdit,
        label: label ?? '',
        value: value ?? '',
      ),
    );

    if (result == null) return;

    final fieldKey = key ?? _keyFromLabel(result['label']!);

    try {
      await UserService.userDoc(user.uid).update({
        'extra.$fieldKey': {
          'label': isEdit ? label : result['label'],
          'value': result['value'],
        },
        'updated_at': FieldValue.serverTimestamp(),
      });
      _snack(isEdit ? 'Data diperbarui' : 'Data ditambahkan');
    } catch (e) {
      _snack('Gagal menyimpan data: $e');
    }
  }

  // ==========================================
  // DELETE: HAPUS DATA TAMBAHAN
  // ==========================================

  Future<void> _deleteExtra(User user, String key, String label) async {
    final ok = await _confirm(
      'Hapus "$label"?',
      'Data ini akan dihapus permanen.',
    );
    if (!ok) return;

    try {
      await UserService.userDoc(user.uid).update({
        'extra.$key': FieldValue.delete(),
        'updated_at': FieldValue.serverTimestamp(),
      });
      _snack('Data dihapus');
    } catch (e) {
      _snack('Gagal menghapus: $e');
    }
  }

  // ==========================================
  // BUILD UI
  // ==========================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),

      body: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),

        builder: (context, authSnap) {
          if (authSnap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final user = authSnap.data;

          if (user == null) {
            return const Center(child: Text('Silakan login terlebih dahulu.'));
          }

          // ==========================================
          // REALTIME FIRESTORE PROFILE
          // ==========================================

          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: UserService.userDoc(user.uid).snapshots(),

            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }

              if (snap.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text('Gagal memuat profil: ${snap.error}'),
                  ),
                );
              }

              final doc = snap.data;

              // ==========================================
              // DOKUMEN BELUM ADA
              // ==========================================

              if (doc == null || !doc.exists) {
                if (_createFailed) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Data profil belum tersedia.'),
                        const SizedBox(height: 12),
                        ElevatedButton(
                          onPressed: () => _createProfileDoc(user),
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  );
                }

                if (!_creatingDoc) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) {
                      _createProfileDoc(user);
                    }
                  });
                }

                return const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text('Menyiapkan data profil...'),
                    ],
                  ),
                );
              }

              final data = doc.data()!;

              // Data tambahan (custom field)
              final rawExtra = data['extra'];
              final extra = <String, Map<String, dynamic>>{};
              if (rawExtra is Map) {
                rawExtra.forEach((k, v) {
                  if (v is Map) {
                    extra[k.toString()] = Map<String, dynamic>.from(v);
                  }
                });
              }
              final extraKeys = extra.keys.toList()..sort();

              // ==========================================
              // PROFILE CONTENT
              // ==========================================

              return RefreshIndicator(
                onRefresh: () => UserService.ensureUserDocument(user),

                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(20),
                  children: [
                    const SizedBox(height: 10),

                    // FOTO PROFIL
                    const Center(
                      child: CircleAvatar(
                        radius: 50,
                        child: Icon(Icons.person, size: 50),
                      ),
                    ),

                    const SizedBox(height: 14),

                    // NAMA
                    Center(
                      child: Text(
                        data['name']?.toString() ?? 'Mahasiswa',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),

                    const SizedBox(height: 4),

                    // EMAIL
                    Center(
                      child: Text(
                        data['email']?.toString() ?? user.email ?? '-',
                        style: const TextStyle(color: Colors.grey),
                      ),
                    ),

                    const SizedBox(height: 14),

                    // TOMBOL EDIT PROFIL
                    Center(
                      child: OutlinedButton.icon(
                        onPressed: () => _editProfile(user, data),
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Edit Profil'),
                      ),
                    ),

                    const SizedBox(height: 20),

                    // ==========================================
                    // INFORMASI MAHASISWA
                    // ==========================================
                    _info(
                      Icons.badge_outlined,
                      'NIM',
                      data['nim'],
                      onEdit: () => _editProfile(user, data),
                      onDelete: () => _deleteMainField(user, 'NIM', ['nim']),
                    ),

                    _info(
                      Icons.account_balance_outlined,
                      'Fakultas',
                      data['fakultas'] ?? data['faculty'],
                      onEdit: () => _editProfile(user, data),
                      onDelete: () => _deleteMainField(user, 'Fakultas', [
                        'fakultas',
                        'faculty',
                      ]),
                    ),

                    _info(
                      Icons.school_outlined,
                      'Program Studi',
                      data['prodi'],
                      onEdit: () => _editProfile(user, data),
                      onDelete: () =>
                          _deleteMainField(user, 'Program Studi', ['prodi']),
                    ),

                    // Role & poin reputasi: hanya tampil (tidak bisa diubah user)
                    _info(
                      Icons.person_outline,
                      'Role',
                      data['role'] ?? 'mahasiswa',
                    ),

                    _info(
                      Icons.star_outline,
                      'Poin Reputasi',
                      data['reputation_score'],
                    ),

                    const SizedBox(height: 10),

                    // ==========================================
                    // DATA TAMBAHAN (CREATE / UPDATE / DELETE)
                    // ==========================================
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Data Tambahan',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => _addOrEditExtra(user),
                          icon: const Icon(Icons.add),
                          label: const Text('Tambah'),
                        ),
                      ],
                    ),

                    if (extraKeys.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'Belum ada data tambahan. Tekan "Tambah" untuk membuat.',
                          style: TextStyle(color: Colors.grey),
                        ),
                      )
                    else
                      ...extraKeys.map((k) {
                        final label = extra[k]!['label']?.toString() ?? k;
                        final value = extra[k]!['value']?.toString() ?? '';
                        return _info(
                          Icons.label_outline,
                          label,
                          value,
                          onEdit: () => _addOrEditExtra(
                            user,
                            key: k,
                            label: label,
                            value: value,
                          ),
                          onDelete: () => _deleteExtra(user, k, label),
                        );
                      }),

                    const SizedBox(height: 20),

                    // ==========================================
                    // BARANG YANG DISETUJUI
                    // ==========================================
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const ApprovedItemsScreen(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.check_circle_outline),
                        label: const Text(
                          'Barang yang Disetujui',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4358B8),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const MyReportsScreen(),
                          ),
                        ),
                        icon: const Icon(Icons.inventory_2_outlined),
                        label: const Text('Laporan Saya'),
                      ),
                    ),

                    const SizedBox(height: 12),

                    // ==========================================
                    // LOGOUT
                    // ==========================================
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: OutlinedButton.icon(
                        onPressed: () => logout(context),
                        icon: const Icon(Icons.logout),
                        label: const Text('LOGOUT'),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  // ==========================================
  // WIDGET INFORMASI PROFIL
  // ==========================================

  Widget _info(
    IconData icon,
    String title,
    Object? value, {
    VoidCallback? onEdit,
    VoidCallback? onDelete,
  }) {
    final v = value?.toString().trim() ?? '';

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(v.isEmpty ? '-' : v),
        trailing: (onEdit == null && onDelete == null)
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (onEdit != null)
                    IconButton(
                      tooltip: 'Edit',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: onEdit,
                    ),
                  if (onDelete != null && v.isNotEmpty)
                    IconButton(
                      tooltip: 'Hapus',
                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                      onPressed: onDelete,
                    ),
                ],
              ),
      ),
    );
  }
}

// =====================================================================
// BOTTOM SHEET: EDIT DATA UTAMA
// =====================================================================

class _EditProfileSheet extends StatefulWidget {
  final String name;
  final String nim;
  final String fakultas;
  final String prodi;

  const _EditProfileSheet({
    required this.name,
    required this.nim,
    required this.fakultas,
    required this.prodi,
  });

  @override
  State<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<_EditProfileSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _nim;
  late final TextEditingController _fakultas;
  late final TextEditingController _prodi;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.name);
    _nim = TextEditingController(text: widget.nim);
    _fakultas = TextEditingController(text: widget.fakultas);
    _prodi = TextEditingController(text: widget.prodi);
  }

  @override
  void dispose() {
    _name.dispose();
    _nim.dispose();
    _fakultas.dispose();
    _prodi.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, {
      'name': _name.text.trim(),
      'nim': _nim.text.trim(),
      'fakultas': _fakultas.text.trim(),
      'prodi': _prodi.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Edit Profil',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nama',
                  border: OutlineInputBorder(),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Nama wajib diisi' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nim,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'NIM',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _fakultas,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Fakultas',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _prodi,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Program Studi',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: _save,
                  child: const Text('Simpan'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// BOTTOM SHEET: TAMBAH / EDIT DATA TAMBAHAN
// =====================================================================

class _ExtraFieldSheet extends StatefulWidget {
  final bool isEdit;
  final String label;
  final String value;

  const _ExtraFieldSheet({
    required this.isEdit,
    required this.label,
    required this.value,
  });

  @override
  State<_ExtraFieldSheet> createState() => _ExtraFieldSheetState();
}

class _ExtraFieldSheetState extends State<_ExtraFieldSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _label;
  late final TextEditingController _value;

  @override
  void initState() {
    super.initState();
    _label = TextEditingController(text: widget.label);
    _value = TextEditingController(text: widget.value);
  }

  @override
  void dispose() {
    _label.dispose();
    _value.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, {
      'label': _label.text.trim(),
      'value': _value.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.isEdit ? 'Edit Data' : 'Tambah Data',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _label,
                enabled: !widget.isEdit,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nama data (contoh: No. HP, Instagram)',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Nama data wajib diisi'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _value,
                decoration: const InputDecoration(
                  labelText: 'Isi data',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Isi data wajib diisi'
                    : null,
              ),
              const SizedBox(height: 20),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: _save,
                  child: Text(widget.isEdit ? 'Simpan Perubahan' : 'Tambah'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
