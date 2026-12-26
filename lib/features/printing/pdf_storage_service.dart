import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class PdfStorageService {
  /// Keeps spaces and parentheses intact (no underscores).
  /// Replaces only OS-illegal filename characters (including `/`) with `-`.
  static String sanitizeFileName(String raw) {
    var name = raw.trim();
    if (name.toLowerCase().endsWith('.pdf')) {
      name = name.substring(0, name.length - 4).trim();
    }
    name = name
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '-')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'-{2,}'), '-')
        .replaceAll(RegExp(r'^[.\s-]+|[.\s-]+$'), '');
    return name.isEmpty ? 'Document' : name;
  }

  static Future<Directory> resolveBillsDirectory() async {
    if (Platform.isWindows) {
      final preferred = Directory(r'C:\Users\DEEPAK\Desktop\Bills');
      try {
        await preferred.create(recursive: true);
        return preferred;
      } catch (_) {
        final profile = Platform.environment['USERPROFILE'];
        if (profile != null && profile.isNotEmpty) {
          final fallback = Directory(p.join(profile, 'Desktop', 'Bills'));
          await fallback.create(recursive: true);
          return fallback;
        }
      }
    }

    if (Platform.isAndroid) {
      final docsDirs = await getExternalStorageDirectories(
        type: StorageDirectory.documents,
      );
      if (docsDirs != null && docsDirs.isNotEmpty) {
        final dir = Directory(p.join(docsDirs.first.path, 'Bills'));
        await dir.create(recursive: true);
        return dir;
      }
      final downloadBills = Directory('/storage/emulated/0/Download/Bills');
      try {
        await downloadBills.create(recursive: true);
        return downloadBills;
      } catch (_) {}
    }

    final base = Platform.isMacOS || Platform.isLinux
        ? Directory(
            p.join(Platform.environment['HOME'] ?? '.', 'Desktop', 'Bills'),
          )
        : await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'Bills'));
    await dir.create(recursive: true);
    return dir;
  }

  static Future<File> savePdf({
    required Uint8List bytes,
    required String fileName,
  }) async {
    final dir = await resolveBillsDirectory();
    final clean = sanitizeFileName(fileName);
    final file = File(p.join(dir.path, '$clean.pdf'));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  static Future<void> shareToWhatsApp({
    required File file,
    required String message,
    String? phone,
  }) async {
    final digits = (phone ?? '').replaceAll(RegExp(r'[^0-9]'), '');

    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      await Clipboard.setData(
        ClipboardData(text: '$message\nSaved PDF: ${file.path}'),
      );
      final encoded = Uri.encodeComponent(message);
      final uri = digits.isNotEmpty
          ? Uri.parse('https://wa.me/$digits?text=$encoded')
          : Uri.parse('https://web.whatsapp.com/send?text=$encoded');
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw Exception('Unable to open WhatsApp Web');
      }
      return;
    }

    await Share.shareXFiles([
      XFile(file.path, mimeType: 'application/pdf'),
    ], text: message);
  }
}
