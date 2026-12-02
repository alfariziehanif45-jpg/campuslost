import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class SubmitClaimScreen extends StatefulWidget {
  final String itemId;
  final String itemTitle;

  const SubmitClaimScreen({
    super.key,
    required this.itemId,
    required this.itemTitle,
  });

  @override
  State<SubmitClaimScreen> createState() => _SubmitClaimScreenState();
}

class _SubmitClaimScreenState extends State<SubmitClaimScreen> {
  final TextEditingController _proofController = TextEditingController();
  bool _isLoading = false;

  Future<void> _submitClaim() async {
    if (_proofController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bukti klaim tidak boleh kosong!')),
      );
      return;
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    setState(() => _isLoading = true);

    try {
      // 1. Cek apakah user sudah pernah mengklaim barang ini sebelumnya
      final existing = await FirebaseFirestore.instance
          .collection('claims')
          .where('itemId', isEqualTo: widget.itemId)
          .where('userId', isEqualTo: user.uid)
          .get();

      final activeClaimExists = existing.docs.any((doc) {
        final status =
            (doc.data()['status'] ?? doc.data()['claim_status'] ?? 'PENDING')
                .toString()
                .toUpperCase();
        return status != 'REJECTED';
      });
      if (activeClaimExists) {
        throw 'Anda sudah mengajukan klaim untuk barang ini.';
      }

      // 2. Simpan data klaim ke Firestore
      final firestore = FirebaseFirestore.instance;
      final admins = await firestore
          .collection('users')
          .where('role', isEqualTo: 'admin')
          .get();
      final batch = firestore.batch();
      final claimRef = firestore.collection('claims').doc();
      batch.set(claimRef, {
        'type': 'OWNERSHIP_CLAIM',
        'itemId': widget.itemId,
        'item_id': widget.itemId,
        'itemName': widget.itemTitle, // ✅ TAMBAHAN: Simpan nama barang
        'userId': user.uid,
        'claimant_user_id': user.uid,
        'userEmail':
            user.email ?? 'Tidak ada email', // ✅ TAMBAHAN: Simpan email user
        'answer': _proofController.text.trim(),
        'status': 'PENDING',
        'claim_status': 'PENDING',
        'createdAt': FieldValue.serverTimestamp(),
        'created_at': FieldValue.serverTimestamp(),
      });
      for (final admin in admins.docs) {
        final notificationRef = firestore.collection('notifications').doc();
        batch.set(notificationRef, {
          'userId': admin.id,
          'title': 'Klaim kepemilikan menunggu verifikasi',
          'message': 'Ada klaim baru untuk barang ${widget.itemTitle}.',
          'type': 'OWNERSHIP_CLAIM_SUBMITTED',
          'itemId': widget.itemId,
          'claimId': claimRef.id,
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Klaim berhasil diajukan! Menunggu verifikasi admin.',
            ),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gagal: $e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _proofController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ajukan Klaim')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Barang yang diklaim:',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              widget.itemTitle,
              style: const TextStyle(fontSize: 18, color: Colors.blue),
            ),
            const SizedBox(height: 20),
            const Text(
              'Bukti Kepemilikan *',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Jelaskan ciri-ciri khusus barang (misal: goresan, isi dompet, atau kode unik) agar admin dapat memverifikasi.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _proofController,
              maxLines: 5,
              decoration: InputDecoration(
                hintText: 'Tuliskan bukti kepemilikan Anda di sini...',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: _isLoading ? null : _submitClaim,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _isLoading
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text(
                        'Kirim Klaim',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
