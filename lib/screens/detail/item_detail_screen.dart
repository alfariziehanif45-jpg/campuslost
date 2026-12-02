import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../models/item_model.dart';
import '../claim/submit_claim_screen.dart';

// Sesuaikan path import di bawah ini dengan struktur project kamu
// import '../claim/claim_screen.dart';

class ItemDetailScreen extends StatefulWidget {
  final ItemModel item;

  const ItemDetailScreen({super.key, required this.item});

  @override
  State<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends State<ItemDetailScreen> {
  bool _isLoading = false;

  Future<void> _submitFindingReport() async {
    final User? currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Silakan login terlebih dahulu.')),
      );
      return;
    }

    if (currentUser.uid == widget.item.userId) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ini adalah laporan barang Anda sendiri.'),
        ),
      );
      return;
    }

    if (!widget.item.isLost || !widget.item.isApproved) return;

    final proofController = TextEditingController();

    final proof = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Laporkan barang ditemukan'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Jelaskan kapan dan di mana barang ini ditemukan. Laporan akan ditinjau admin sebelum pemilik diberi tahu.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: proofController,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: 'Contoh: ditemukan di kelas 3.1 sekitar pukul 14.00',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, proofController.text.trim()),
            child: const Text('Kirim ke admin'),
          ),
        ],
      ),
    );
    proofController.dispose();

    if (proof == null) return;
    if (proof.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Isi keterangan temuan terlebih dahulu.')),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final firestore = FirebaseFirestore.instance;
      final duplicate = await firestore
          .collection('claims')
          .where('itemId', isEqualTo: widget.item.id)
          .where('userId', isEqualTo: currentUser.uid)
          .get();
      if (duplicate.docs.any(
        (doc) =>
            doc.data()['type'] == 'FINDING_REPORT' &&
            (doc.data()['status'] ?? 'PENDING').toString().toUpperCase() !=
                'REJECTED',
      )) {
        throw StateError(
          'Kamu sudah mengirim laporan temuan untuk barang ini.',
        );
      }

      final admins = await firestore
          .collection('users')
          .where('role', isEqualTo: 'admin')
          .get();
      final batch = firestore.batch();
      final claimRef = firestore.collection('claims').doc();
      batch.set(claimRef, {
        'type': 'FINDING_REPORT',
        'itemId': widget.item.id,
        'item_id': widget.item.id,
        'itemName': widget.item.title,
        'userId': currentUser.uid,
        'claimant_user_id': currentUser.uid,
        'answer': proof,
        'proof_answer': proof,
        'status': 'PENDING',
        'claim_status': 'PENDING',
        'createdAt': FieldValue.serverTimestamp(),
        'created_at': FieldValue.serverTimestamp(),
      });
      for (final admin in admins.docs) {
        final notification = firestore.collection('notifications').doc();
        batch.set(notification, {
          'userId': admin.id,
          'title': 'Laporan temuan menunggu verifikasi',
          'message':
              'Ada mahasiswa yang melaporkan menemukan ${widget.item.title}.',
          'type': 'FINDING_REPORT_SUBMITTED',
          'itemId': widget.item.id,
          'claimId': claimRef.id,
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Laporan temuan dikirim dan menunggu verifikasi admin.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Gagal mengirim laporan: $e')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _confirmItemReceived() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Konfirmasi barang diterima'),
        content: const Text(
          'Apakah barang sudah benar-benar kamu terima dari penemu?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Belum'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Ya, sudah diterima'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _isLoading = true);
    try {
      final firestore = FirebaseFirestore.instance;
      final itemRef = firestore.collection('items').doc(widget.item.id);
      final batch = firestore.batch();
      batch.update(itemRef, {
        'status': 'RECEIVED',
        'is_received_by_owner': true,
        'isReceivedByOwner': true,
        'receivedAt': FieldValue.serverTimestamp(),
      });
      final finderId = widget.item.isLost
          ? widget.item.findingUserId
          : widget.item.claimedByUserId;
      if (finderId.isNotEmpty) {
        final notification = firestore.collection('notifications').doc();
        batch.set(notification, {
          'userId': finderId,
          'title': 'Barang sudah diterima pemilik',
          'message':
              'Pemilik mengonfirmasi telah menerima ${widget.item.title}.',
          'type': 'ITEM_RECEIVED',
          'itemId': widget.item.id,
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Barang berhasil dikonfirmasi diterima.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gagal mengonfirmasi: $error')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _markSelfRecovered() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tandai barang ditemukan'),
        content: const Text(
          'Konfirmasi bahwa kamu sendiri sudah menemukan kembali barang ini. Laporan akan ditandai selesai.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Ya, sudah ditemukan'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _isLoading = true);
    try {
      await FirebaseFirestore.instance
          .collection('items')
          .doc(widget.item.id)
          .update({
            'status': 'RECEIVED',
            'resolutionType': 'SELF_RECOVERED',
            'is_received_by_owner': true,
            'isReceivedByOwner': true,
            'receivedAt': FieldValue.serverTimestamp(),
          });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Laporan ditandai selesai.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memperbarui laporan: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildItemImage() {
    final item = widget.item;
    final encodedImage = item.imageData.trim();

    if (encodedImage.isNotEmpty) {
      try {
        return Image.memory(
          base64Decode(encodedImage),
          width: double.infinity,
          height: 250,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _buildImagePlaceholder(),
        );
      } catch (_) {
        return _buildImagePlaceholder();
      }
    }

    final imageUrl = item.imageUrl.trim();
    if (imageUrl.isNotEmpty) {
      return Image.network(
        imageUrl,
        width: double.infinity,
        height: 250,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _buildImagePlaceholder(),
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return Container(
            width: double.infinity,
            height: 250,
            color: AppColors.surfaceContainerLow,
            alignment: Alignment.center,
            child: const CircularProgressIndicator(),
          );
        },
      );
    }

    return _buildImagePlaceholder();
  }

  Widget _buildImagePlaceholder() {
    return Container(
      width: double.infinity,
      height: 250,
      color: AppColors.surfaceContainerLow,
      alignment: Alignment.center,
      child: const Icon(
        Icons.image_not_supported_outlined,
        size: 80,
        color: AppColors.textMuted,
      ),
    );
  }

  Widget? _buildActions(ItemModel item) {
    final user = FirebaseAuth.instance.currentUser;
    final isOwner = user?.uid == item.userId;
    if (!item.isApproved || item.isReviewRejected || user == null) return null;

    if (item.isLost && isOwner && item.isMatchedPendingOwner) {
      return SizedBox(
        width: double.infinity,
        height: 52,
        child: ElevatedButton.icon(
          onPressed: _isLoading ? null : _confirmItemReceived,
          icon: const Icon(Icons.check_circle_outline),
          label: Text(
            _isLoading ? 'MEMPROSES...' : 'Konfirmasi Barang Sudah Diterima',
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primaryContainer,
            foregroundColor: Colors.white,
          ),
        ),
      );
    }

    if (item.isFound && isOwner && item.status.toUpperCase() == 'CLAIMED') {
      return SizedBox(
        width: double.infinity,
        height: 52,
        child: ElevatedButton.icon(
          onPressed: _isLoading ? null : _confirmItemReceived,
          icon: const Icon(Icons.check_circle_outline),
          label: const Text('Konfirmasi Barang Sudah Diserahkan'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primaryContainer,
            foregroundColor: Colors.white,
          ),
        ),
      );
    }

    if (item.isLost && isOwner && !item.isReceived) {
      return SizedBox(
        width: double.infinity,
        height: 52,
        child: OutlinedButton.icon(
          onPressed: _isLoading ? null : _markSelfRecovered,
          icon: const Icon(Icons.check_circle_outline),
          label: const Text('Saya Menemukan Barang Saya'),
        ),
      );
    }

    if (isOwner) return null;

    if (item.isLost && !item.isReceived && !item.isMatchedPendingOwner) {
      return SizedBox(
        width: double.infinity,
        height: 52,
        child: ElevatedButton.icon(
          onPressed: _isLoading ? null : _submitFindingReport,
          icon: _isLoading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.front_hand),
          label: Text(_isLoading ? 'MENGIRIM...' : 'Saya Menemukan Barang Ini'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primaryContainer,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      );
    }

    if (item.isFound && item.status.toUpperCase() == 'OPEN') {
      return SizedBox(
        width: double.infinity,
        height: 52,
        child: OutlinedButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  SubmitClaimScreen(itemId: item.id, itemTitle: item.title),
            ),
          ),
          icon: const Icon(Icons.verified_user_outlined),
          label: const Text('Ajukan Klaim Kepemilikan'),
        ),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          item.isLost ? 'Detail Barang Hilang' : 'Detail Barang Temuan',
        ),
        elevation: 0,
        backgroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildItemImage(),

            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Status Badge
                  Builder(
                    builder: (context) {
                      final statusColor =
                          item.isReviewPending || item.isMatchedPendingOwner
                          ? Colors.orange.shade800
                          : (item.isReceived || item.isFound)
                          ? Colors.green.shade700
                          : Colors.red.shade700;
                      final statusBackground =
                          item.isReviewPending || item.isMatchedPendingOwner
                          ? Colors.orange.shade50
                          : (item.isReceived || item.isFound)
                          ? Colors.green.shade50
                          : Colors.red.shade50;
                      final statusBorder =
                          item.isReviewPending || item.isMatchedPendingOwner
                          ? Colors.orange.shade200
                          : (item.isReceived || item.isFound)
                          ? Colors.green.shade200
                          : Colors.red.shade200;
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: statusBackground,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: statusBorder),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              item.isReviewPending
                                  ? Icons.hourglass_top
                                  : item.isReceived
                                  ? Icons.check_circle_outline
                                  : item.isFound
                                  ? Icons.inventory_2_outlined
                                  : Icons.search,
                              size: 16,
                              color: statusColor,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              item.displayStatusLabel,
                              style: TextStyle(
                                color: statusColor,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 16),

                  // Judul Barang
                  Text(
                    item.title,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: AppColors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Info Grid (Kategori, Warna, Lokasi)
                  _buildInfoItem(
                    Icons.category_outlined,
                    'Kategori',
                    item.category,
                  ),
                  _buildInfoItem(
                    Icons.color_lens_outlined,
                    'Warna',
                    item.color.isEmpty ? '-' : item.color,
                  ),
                  _buildInfoItem(
                    Icons.location_on_outlined,
                    'Lokasi Terakhir',
                    item.locationName,
                  ),

                  const SizedBox(height: 24),

                  // Deskripsi
                  const Text(
                    'Deskripsi Barang',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    item.description.isEmpty
                        ? 'Tidak ada deskripsi.'
                        : item.description,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.5,
                      color: AppColors.onSurface,
                    ),
                  ),

                  const SizedBox(height: 40),

                  if (_buildActions(item) case final action?) action,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoItem(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.primaryContainer, size: 24),
          ),
          const SizedBox(width: 16),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.onSurface,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
