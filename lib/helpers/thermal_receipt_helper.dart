import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/transaksi.dart';

class ThermalReceiptHelper {
  static final NumberFormat _currency = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );

  static Widget buildProductImage(
    String gambarUrl, {
    double? height,
    double? width,
    BoxFit fit = BoxFit.cover,
  }) {
    final fallbackBox = Container(
      height: height,
      width: width,
      color: Colors.grey.shade200,
      alignment: Alignment.center,
      child: const Icon(Icons.inventory_2_outlined, size: 36, color: Colors.grey),
    );

    if (gambarUrl.trim().isEmpty) return fallbackBox;

    if (gambarUrl.startsWith('data:image')) {
      try {
        final commaIdx = gambarUrl.indexOf(',');
        final b64Payload =
            commaIdx != -1 ? gambarUrl.substring(commaIdx + 1) : gambarUrl;
        final Uint8List bytes = base64Decode(b64Payload);
        return Image.memory(
          bytes,
          height: height,
          width: width,
          fit: fit,
          errorBuilder: (context, error, stackTrace) => fallbackBox,
        );
      } catch (_) {
        return fallbackBox;
      }
    }

    return Image.network(
      gambarUrl,
      height: height,
      width: width,
      fit: fit,
      errorBuilder: (context, error, stackTrace) => fallbackBox,
    );
  }

  static Future<Map<String, String>> loadProfilToko() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'nama_toko': prefs.getString('nama_toko') ?? 'SmartKasir Poliban',
      'alamat_toko': prefs.getString('alamat_toko') ??
          'Jl. Brigjend H. Hasan Basry, Banjarmasin',
      'no_wa': prefs.getString('no_wa') ?? '081234567890',
      'footer_struk': prefs.getString('footer_struk') ??
          'Terima Kasih Atas Kunjungan Anda! Barang yang sudah dibeli tidak dapat ditukar.',
    };
  }

  static String _center32(String text) {
    final String clean = text.trim();
    if (clean.length >= 32) return clean.substring(0, 32);
    final int padLeft = ((32 - clean.length) ~/ 2) + clean.length;
    return clean.padLeft(padLeft).padRight(32);
  }

  static String _leftRight32(String left, String right) {
    final int maxLeft = 32 - right.length - 1;
    final String safeLeft =
        left.length > maxLeft ? left.substring(0, maxLeft) : left;
    final int spaces = 32 - safeLeft.length - right.length;
    return '$safeLeft${' ' * (spaces > 0 ? spaces : 1)}$right';
  }

  static String generateThermalText58mm({
    required Transaksi transaksi,
    required List<DetailTransaksi> details,
    required Map<String, String> profilToko,
  }) {
    final StringBuffer sb = StringBuffer();
    final String namaToko = profilToko['nama_toko'] ?? 'SmartKasir Poliban';
    final String alamatToko = profilToko['alamat_toko'] ?? 'Banjarmasin';
    final String noWa = profilToko['no_wa'] ?? '081234567890';
    final String footerStruk = profilToko['footer_struk'] ?? 'Terima Kasih!';

    String tglFormatted = transaksi.tanggalTransaksi;
    try {
      final DateTime dt = DateTime.parse(transaksi.tanggalTransaksi);
      tglFormatted = DateFormat('dd/MM/yyyy HH:mm').format(dt);
    } catch (_) {}

    sb.writeln('================================');
    sb.writeln(_center32(namaToko.toUpperCase()));
    sb.writeln(_center32(alamatToko));
    sb.writeln(_center32('WA: $noWa'));
    sb.writeln('================================');
    sb.writeln(_leftRight32('No Faktur:', transaksi.nomorFaktur));
    sb.writeln(_leftRight32('Tanggal:', tglFormatted));
    sb.writeln(_leftRight32('Kasir:', transaksi.namaKaryawan ?? 'Kasir'));
    sb.writeln(_leftRight32('Pelanggan:', transaksi.namaPelanggan ?? 'Umum'));
    sb.writeln(_leftRight32('Metode:', transaksi.metodePembayaran));
    sb.writeln('--------------------------------');

    for (final DetailTransaksi item in details) {
      final String nama = item.namaProduk.length > 32
          ? item.namaProduk.substring(0, 32)
          : item.namaProduk;
      sb.writeln(nama);
      final String qtyHarga =
          '  ${item.jumlahQty} x ${_currency.format(item.hargaSatuan)}';
      final String subStr = _currency.format(item.subtotal);
      sb.writeln(_leftRight32(qtyHarga, subStr));
    }

    sb.writeln('--------------------------------');
    sb.writeln(_leftRight32('Total Item:', '${transaksi.totalItem} Pcs'));
    sb.writeln(_leftRight32('TOTAL TAGIHAN:', _currency.format(transaksi.totalBelanja)));
    sb.writeln(_leftRight32('TUNAI/BAYAR:', _currency.format(transaksi.nominalBayar)));
    sb.writeln(_leftRight32('KEMBALIAN:', _currency.format(transaksi.nominalKembali)));
    sb.writeln('================================');
    sb.writeln(_center32(footerStruk));
    sb.writeln(_center32('*** LUNAS & SAH ***'));
    return sb.toString();
  }

  static String generateCsvReport(List<Transaksi> listTransaksi) {
    final StringBuffer sb = StringBuffer();
    sb.writeln(
      'Nomor Faktur,Tanggal Transaksi,Kasir,Pelanggan,Metode Pembayaran,Total Item,Total Belanja (Rp),Nominal Bayar (Rp),Kembalian (Rp)',
    );
    for (final Transaksi t in listTransaksi) {
      final String kasir = (t.namaKaryawan ?? 'Ahmad Kasir').replaceAll(',', ' ');
      final String plg = (t.namaPelanggan ?? 'Pelanggan Umum').replaceAll(',', ' ');
      sb.writeln(
        '${t.nomorFaktur},${t.tanggalTransaksi},$kasir,$plg,${t.metodePembayaran},${t.totalItem},${t.totalBelanja.toInt()},${t.nominalBayar.toInt()},${t.nominalKembali.toInt()}',
      );
    }
    return sb.toString();
  }

  static Future<void> showThermalPreviewDialog(
    BuildContext context, {
    required Transaksi transaksi,
    required List<DetailTransaksi> details,
  }) async {
    final Map<String, String> profilToko = await loadProfilToko();
    final String teksStruk = generateThermalText58mm(
      transaksi: transaksi,
      details: details,
      profilToko: profilToko,
    );

    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          backgroundColor: const Color(0xFFF8FAFC),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.print_outlined, color: Color(0xFF1E3A8A)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Struk Thermal 58mm (ESC/POS)',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1E3A8A),
                  ),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade300),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.05),
                        blurRadius: 6,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: SelectableText(
                    teksStruk,
                    style: const TextStyle(
                      fontFamily: 'Courier',
                      fontSize: 11.5,
                      height: 1.35,
                      color: Color(0xFF0F172A),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Format monospaced 32-kolom standar printer Bluetooth Thermal 58mm.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
          actionsAlignment: MainAxisAlignment.spaceBetween,
          actions: [
            TextButton.icon(
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Salin', style: TextStyle(fontSize: 12)),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: teksStruk));
                if (!ctx.mounted) return;
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(
                    content: Text('Teks struk thermal berhasil disalin ke Clipboard!'),
                    backgroundColor: Color(0xFF1E3A8A),
                  ),
                );
              },
            ),
            TextButton.icon(
              icon: const Icon(Icons.chat_outlined, size: 16, color: Colors.green),
              label: const Text(
                'Kirim WA',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.green,
                  fontWeight: FontWeight.bold,
                ),
              ),
              onPressed: () async {
                final String encoded = Uri.encodeComponent('');
                                final Uri waUri = Uri.parse('https://wa.me/?text=$encoded');
                await launchUrl(waUri, mode: LaunchMode.externalApplication);
              },
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1E3A8A),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              icon: const Icon(Icons.bluetooth, size: 16),
              label: const Text('Tutup', style: TextStyle(fontSize: 12)),
              onPressed: () => Navigator.of(ctx).pop(),
            ),
          ],
        );
      },
    );
  }

  static Future<void> showCsvPreviewDialog(
    BuildContext context, {
    required List<Transaksi> listTransaksi,
  }) async {
    final String csv = generateCsvReport(listTransaksi);

    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          title: const Text('Laporan CSV'),
          content: SingleChildScrollView(
            child: SelectableText(
              csv,
              style: const TextStyle(fontFamily: 'Courier', fontSize: 11),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: csv));
                if (!ctx.mounted) return;
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('CSV berhasil disalin!')),
                );
              },
              child: const Text('Salin'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Tutup'),
            ),
          ],
        );
      },
    );
  }
}