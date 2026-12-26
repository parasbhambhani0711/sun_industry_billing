import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';

import '../../core/formatters.dart';
import '../../models/company.dart';
import '../../models/invoice.dart';
import '../../models/party.dart';
import '../bills/bill_repository.dart';
import '../ledger/ledger_repository.dart';
import 'invoice_pdf_builder.dart';
import 'ledger_pdf_builder.dart';
import 'pdf_storage_service.dart';

Future<void> openInvoiceExport({
  required BuildContext context,
  required Company company,
  required FinancialYear fy,
  required Invoice invoice,
  Party? party,
}) {
  final initialName = party != null
      ? '${invoice.invoiceNo} -${party.name}'
      : invoice.invoiceNo;

  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _PrintExportDialog(
      subtitle: party != null
          ? '${invoice.invoiceNo} ·${party.name}'
          : invoice.invoiceNo,
      initialFileName: initialName,
      initialWhatsappPhone: party?.phone,
      shareMessageBuilder: (resolvedParty) =>
          '${company.name} —${invoice.invoiceNo}${resolvedParty != null ? ' - ${resolvedParty.name}' : ''}',
      loader: () async {
        final results = await Future.wait<Object?>([
          party != null
              ? Future<Party?>.value(party)
              : BillsRepository.fetchPartyById(invoice.partyId),
          BillsRepository.fetchInvoiceItems(invoice.id),
        ]);

        final resolvedParty = results[0] as Party?;
        final items =
            (results[1] as List<InvoiceItem>?) ?? const <InvoiceItem>[];
        if (resolvedParty == null) {
          throw Exception('Party details not found for PDF.');
        }

        final bytes = await InvoicePdfBuilder.build(
          company: company,
          fy: fy,
          invoice: invoice,
          party: resolvedParty,
          items: items,
        );

        return _LoadedPdfPayload(
          bytes: bytes,
          defaultFileName: '${invoice.invoiceNo} -${resolvedParty.name}',
          subtitle: '${invoice.invoiceNo} ·${resolvedParty.name}',
          party: resolvedParty,
        );
      },
    ),
  );
}

Future<void> openLedgerExport({
  required BuildContext context,
  required Company company,
  required FinancialYear fy,
  required Party party,
  required DateTime fromDate,
  required DateTime toDate,
  required LedgerSummary summary,
}) {
  final defaultName = 'Ledger - ${party.name}';
  final period = '${AppFormat.date(fromDate)} to${AppFormat.date(toDate)}';

  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _PrintExportDialog(
      subtitle: '${party.name} ·$period',
      initialFileName: defaultName,
      initialWhatsappPhone: party.phone,
      shareMessageBuilder: (_) => '${company.name} — $defaultName ($period)',
      loader: () async {
        final bytes = await LedgerPdfBuilder.build(
          company: company,
          fy: fy,
          party: party,
          fromDate: fromDate,
          toDate: toDate,
          summary: summary,
        );

        return _LoadedPdfPayload(
          bytes: bytes,
          defaultFileName: defaultName,
          subtitle: '${party.name} ·$period',
          party: party,
        );
      },
    ),
  );
}

class _LoadedPdfPayload {
  final Uint8List bytes;
  final String defaultFileName;
  final String subtitle;
  final Party? party;

  const _LoadedPdfPayload({
    required this.bytes,
    required this.defaultFileName,
    required this.subtitle,
    this.party,
  });
}

class _PrintExportDialog extends StatefulWidget {
  final String subtitle;
  final String initialFileName;
  final String? initialWhatsappPhone;
  final String Function(Party? party) shareMessageBuilder;
  final Future<_LoadedPdfPayload> Function() loader;

  const _PrintExportDialog({
    required this.subtitle,
    required this.initialFileName,
    required this.shareMessageBuilder,
    required this.loader,
    this.initialWhatsappPhone,
  });

  @override
  State<_PrintExportDialog> createState() => _PrintExportDialogState();
}

class _PrintExportDialogState extends State<_PrintExportDialog> {
  static const String _windowsDefaultDir = r'C:\Users\DEEPAK\Desktop\Bills';

  late final TextEditingController _fileNameCtrl = TextEditingController(
    text: widget.initialFileName,
  );
  final FocusNode _fileNameFocus = FocusNode();

  late String _subtitle = widget.subtitle;
  String? _whatsappPhone;
  Party? _resolvedParty;

  Uint8List? _bytes;
  File? _savedFile;
  String? _savedForName;
  late String _displayDir = _isWindows
      ? _windowsDefaultDir
      : 'Device Bills folder';

  bool _openAfterSave = true;
  bool _loading = true;
  bool _busy = false;
  bool _userEditedName = false;
  String? _error;
  String? _statusMessage;
  bool _statusIsError = false;

  bool get _isWindows => !kIsWeb && Platform.isWindows;
  bool get _isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  String get _safeFileName =>
      PdfStorageService.sanitizeFileName(_fileNameCtrl.text);

  bool get _needsSanitizeHint {
    final raw = _fileNameCtrl.text.trim();
    if (raw.isEmpty) return false;
    final stripped = raw.toLowerCase().endsWith('.pdf')
        ? raw.substring(0, raw.length - 4).trim()
        : raw;
    return stripped != _safeFileName;
  }

  @override
  void initState() {
    super.initState();
    _whatsappPhone = widget.initialWhatsappPhone;
    _fileNameCtrl.addListener(_onFileNameChanged);
    if (_isDesktop) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _fileNameFocus.requestFocus();
        _selectAllFileName();
      });
    }
    _loadPdf();
  }

  @override
  void dispose() {
    _fileNameCtrl.removeListener(_onFileNameChanged);
    _fileNameCtrl.dispose();
    _fileNameFocus.dispose();
    super.dispose();
  }

  void _dismissKeyboard() {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _onFileNameChanged() {
    if (mounted) setState(() {});
  }

  void _selectAllFileName() {
    _fileNameCtrl.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _fileNameCtrl.text.length,
    );
  }

  void _setStatus(String msg, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _statusMessage = msg;
      _statusIsError = isError;
    });
  }

  Future<void> _loadPdf() async {
    setState(() {
      _loading = true;
      _error = null;
      _statusMessage = null;
    });
    try {
      final payload = await widget.loader();
      if (!mounted) return;

      _resolvedParty = payload.party;
      _whatsappPhone = payload.party?.phone ?? _whatsappPhone;

      if (!_userEditedName && _fileNameCtrl.text != payload.defaultFileName) {
        _fileNameCtrl.removeListener(_onFileNameChanged);
        _fileNameCtrl.text = payload.defaultFileName;
        _fileNameCtrl.addListener(_onFileNameChanged);
        if (_isDesktop && _fileNameFocus.hasFocus) _selectAllFileName();
      }

      setState(() {
        _bytes = payload.bytes;
        _subtitle = payload.subtitle;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<File> _ensureSavedFile() async {
    final safeName = _safeFileName;
    if (_savedFile != null &&
        _savedForName == safeName &&
        await _savedFile!.exists()) {
      return _savedFile!;
    }

    final bytes = _bytes;
    if (bytes == null) throw Exception('PDF is not ready yet.');

    final file = await PdfStorageService.savePdf(
      bytes: bytes,
      fileName: safeName,
    );
    _savedFile = file;
    _savedForName = safeName;
    if (mounted) {
      setState(() => _displayDir = file.parent.path);
    }
    return file;
  }

  Future<void> _openSavedFile(File file) async {
    if (_isWindows) {
      await Process.run('cmd', ['/c', 'start', '', file.path]);
    } else if (!kIsWeb && Platform.isMacOS) {
      await Process.run('open', [file.path]);
    } else if (!kIsWeb && Platform.isLinux) {
      await Process.run('xdg-open', [file.path]);
    } else if (_bytes != null) {
      await Printing.sharePdf(bytes: _bytes!, filename: '$_safeFileName.pdf');
    }
  }

  Future<void> _openFolder() async {
    if (!_isDesktop) return;
    try {
      final dir = Directory(_displayDir);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      if (_isWindows) {
        await Process.run('explorer', [dir.path]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [dir.path]);
      } else if (Platform.isLinux) {
        await Process.run('xdg-open', [dir.path]);
      }
    } catch (e) {
      _setStatus('Could not open folder: $e', isError: true);
    }
  }

  Future<void> _savePdf() async {
    if (_busy || _loading || _bytes == null) return;
    _dismissKeyboard();
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final file = await _ensureSavedFile();
      if (_openAfterSave) {
        await _openSavedFile(file);
      }
      _setStatus('Saved: ${file.path}');
    } catch (e) {
      _setStatus('Save failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _printPdf() async {
    if (_busy || _loading || _bytes == null) return;
    _dismissKeyboard();
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final bytes = _bytes!;
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: '$_safeFileName.pdf',
      );
    } catch (e) {
      _setStatus('Print failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareWhatsApp() async {
    if (_busy || _loading || _bytes == null) return;
    _dismissKeyboard();
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final file = await _ensureSavedFile();
      await PdfStorageService.shareToWhatsApp(
        file: file,
        message: widget.shareMessageBuilder(_resolvedParty),
        phone: _whatsappPhone,
      );
      _setStatus('Opened WhatsApp share for $_safeFileName.pdf');
    } catch (e) {
      _setStatus('WhatsApp failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openPreviewModal() async {
    final bytes = _bytes;
    if (bytes == null) return;
    _dismissKeyboard();

    final isCompact = MediaQuery.sizeOf(context).width < 600;

    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: EdgeInsets.symmetric(
          horizontal: isCompact ? 10 : 20,
          vertical: isCompact ? 16 : 20,
        ),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880, maxHeight: 740),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainer,
                  border: Border(
                    bottom: BorderSide(
                      color: Theme.of(ctx).colorScheme.outlineVariant,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.picture_as_pdf_rounded, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$_safeFileName.pdf',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close preview',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: PdfPreview(
                  build: (_) async => bytes,
                  pdfFileName: '$_safeFileName.pdf',
                  allowPrinting: true,
                  allowSharing: true,
                  canChangeOrientation: false,
                  canChangePageFormat: false,
                  canDebug: false,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final actionsEnabled = !_loading && !_busy && _bytes != null;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
        const SingleActivator(LogicalKeyboardKey.keyP, control: true):
            _printPdf,
      },
      child: Dialog(
        insetPadding: EdgeInsets.symmetric(
          horizontal: isCompact ? 14 : 18,
          vertical: isCompact ? 16 : 24,
        ),
        clipBehavior: Clip.antiAlias,
        elevation: 18,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 490),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    border: Border(
                      bottom: BorderSide(color: scheme.outlineVariant),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF2563EB), Color(0xFF1D4ED8)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(11),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF2563EB)
                                  .withValues(alpha: 0.28),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.print_rounded,
                          color: Colors.white,
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Print',
                              style: TextStyle(
                                fontSize: 17.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.2,
                              ),
                            ),
                            Text(
                              _subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close (Esc)',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),

                // Body
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // File Type + Open File row
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF450A0A)
                                  : const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: const Color(0xFFEF4444)
                                    .withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.picture_as_pdf_rounded,
                                  color: Color(0xFFDC2626),
                                  size: 16,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'PDF',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: isDark
                                        ? const Color(0xFFFCA5A5)
                                        : const Color(0xFFB91C1C),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => setState(
                              () => _openAfterSave = !_openAfterSave,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: Checkbox(
                                      value: _openAfterSave,
                                      visualDensity: VisualDensity.compact,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      onChanged: (v) => setState(
                                        () => _openAfterSave = v ?? true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Text(
                                    'Open file',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // File Name input
                      const Text(
                        'File Name',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _fileNameCtrl,
                        focusNode: _fileNameFocus,
                        textInputAction: TextInputAction.done,
                        onChanged: (_) => _userEditedName = true,
                        onSubmitted: (_) => _savePdf(),
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                        ),
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: isDark
                              ? const Color(0xFF052E16).withValues(alpha: 0.45)
                              : const Color(0xFFECFDF5),
                          suffixText: '.pdf',
                          suffixStyle: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurfaceVariant,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(
                              color: const Color(0xFF16A34A)
                                  .withValues(alpha: 0.55),
                              width: 1.3,
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(
                              color: Color(0xFF16A34A),
                              width: 1.9,
                            ),
                          ),
                        ),
                      ),
                      if (_needsSanitizeHint) ...[
                        const SizedBox(height: 5),
                        Text(
                          'Saves as: $_safeFileName.pdf',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),

                      // File Path row
                      const Text(
                        'File Path',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: scheme.outlineVariant,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.folder_outlined,
                                    size: 16,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _displayDir,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_isDesktop) ...[
                            const SizedBox(width: 8),
                            IconButton.filledTonal(
                              tooltip: 'Open folder',
                              onPressed: _openFolder,
                              style: IconButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                minimumSize: const Size(42, 42),
                              ),
                              icon: const Icon(
                                Icons.folder_open_rounded,
                                size: 20,
                              ),
                            ),
                          ],
                        ],
                      ),

                      // Loading / Error / Status feedback
                      if (_loading) ...[
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'Preparing PDF...',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ] else if (_error != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: scheme.errorContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _error!,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onErrorContainer,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: _loadPdf,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      ] else if (_statusMessage != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: _statusIsError
                                ? scheme.errorContainer
                                : (isDark
                                      ? const Color(0xFF052E16)
                                      : const Color(0xFFDCFCE7)),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            _statusMessage!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _statusIsError
                                  ? scheme.onErrorContainer
                                  : (isDark
                                        ? const Color(0xFF86EFAC)
                                        : const Color(0xFF166534)),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // Action Buttons
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    border: Border(
                      top: BorderSide(color: scheme.outlineVariant),
                    ),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _ActionTileButton(
                              label: _busy ? 'Working...' : 'Save PDF',
                              icon: Icons.download_rounded,
                              backgroundColor: isDark
                                  ? const Color(0xFF1E293B)
                                  : const Color(0xFFEFF6FF),
                              foregroundColor: isDark
                                  ? const Color(0xFF93C5FD)
                                  : const Color(0xFF1D4ED8),
                              borderColor: const Color(0xFF3B82F6)
                                  .withValues(alpha: 0.45),
                              onTap: actionsEnabled ? _savePdf : null,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _ActionTileButton(
                              label: 'Preview',
                              icon: Icons.visibility_rounded,
                              backgroundColor: isDark
                                  ? const Color(0xFF27272A)
                                  : const Color(0xFFF3F4F6),
                              foregroundColor: scheme.onSurface,
                              borderColor: scheme.outlineVariant,
                              onTap: actionsEnabled ? _openPreviewModal : null,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _ActionTileButton(
                              label: 'WhatsApp',
                              iconWidget: Image.asset(
                                'assets/whatsapp.png',
                                width: 21,
                                height: 21,
                                fit: BoxFit.contain,
                                filterQuality: FilterQuality.medium,
                                errorBuilder: (context, error, stackTrace) {
                                  debugPrint(
                                    'Failed to load assets/whatsapp.png: $error',
                                  );
                                  return const Icon(
                                    Icons.chat_rounded,
                                    size: 19,
                                    color: Colors.white,
                                  );
                                },
                              ),
                              gradient: const LinearGradient(
                                colors: [Color(0xFF22C55E), Color(0xFF15803D)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              foregroundColor: Colors.white,
                              shadowColor: const Color(0xFF16A34A),
                              onTap: actionsEnabled ? _shareWhatsApp : null,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _ActionTileButton(
                              label: 'Print',
                              icon: Icons.print_rounded,
                              gradient: const LinearGradient(
                                colors: [Color(0xFF2563EB), Color(0xFF1E40AF)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              foregroundColor: Colors.white,
                              shadowColor: const Color(0xFF2563EB),
                              onTap: actionsEnabled ? _printPdf : null,
                            ),
                          ),
                        ],
                      ),
                      if (_isDesktop) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Enter Save PDF  ·  Ctrl+P Print  ·  Esc Close',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionTileButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Widget? iconWidget;
  final VoidCallback? onTap;
  final Color foregroundColor;
  final Color? backgroundColor;
  final Color? borderColor;
  final Color? shadowColor;
  final Gradient? gradient;

  const _ActionTileButton({
    required this.label,
    required this.foregroundColor,
    required this.onTap,
    this.icon,
    this.iconWidget,
    this.backgroundColor,
    this.borderColor,
    this.shadowColor,
    this.gradient,
  }) : assert(
         icon != null || iconWidget != null,
         'Provide either icon or iconWidget.',
       );

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final radius = BorderRadius.circular(12);

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 140),
      opacity: enabled ? 1.0 : 0.45,
      child: Container(
        height: 46,
        decoration: BoxDecoration(
          color: gradient == null ? backgroundColor : null,
          gradient: gradient,
          borderRadius: radius,
          border: borderColor != null
              ? Border.all(color: borderColor!, width: 1.2)
              : null,
          boxShadow: enabled && shadowColor != null
              ? [
                  BoxShadow(
                    color: shadowColor!.withValues(alpha: 0.30),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      iconWidget ??
                          Icon(icon, size: 19, color: foregroundColor),
                      const SizedBox(width: 8),
                      Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: foregroundColor,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
