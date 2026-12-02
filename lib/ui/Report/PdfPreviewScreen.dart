import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'package:food_receiver/constants/app_theme.dart';
class PdfPreviewScreen extends StatefulWidget {
  final Uint8List pdfBytes;
  final String fromDate;
  final String toDate;
  final String? title; // default: report preview
  final String? fileName; // default: report name from the dates

  const PdfPreviewScreen({
    super.key,
    required this.pdfBytes,
    this.fromDate = '',
    this.toDate = '',
    this.title,
    this.fileName,
  });

  @override
  State<PdfPreviewScreen> createState() => _PdfPreviewScreenState();
}

class _PdfPreviewScreenState extends State<PdfPreviewScreen> {
  String? _tempPath;
  int _totalPages = 0;
  int _currentPage = 0;
  bool _isReady = false;

  @override
  void initState() {
    super.initState();
    _saveTempFile();
  }

  Future<void> _saveTempFile() async {
    final dir = await getTemporaryDirectory();
    final file = File(
        '${dir.path}/${widget.fileName ?? 'report_${widget.fromDate}_${widget.toDate}.pdf'}');
    await file.writeAsBytes(widget.pdfBytes);
    setState(() => _tempPath = file.path);
  }

  Future<void> _downloadPdf() async {
    try {
      final fileName =
          widget.fileName ?? 'Sales_Report_${widget.fromDate}_${widget.toDate}.pdf';
      String fullPath;

      if (Platform.isAndroid) {
        fullPath = await _saveOnAndroid(fileName);
      } else {
        final dir = await getApplicationDocumentsDirectory();
        fullPath = '${dir.path}/$fileName';
        await File(fullPath).writeAsBytes(widget.pdfBytes);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${'pdf_saved'.tr}:\n$fullPath',
              maxLines: 3, style: const TextStyle(fontFamily: 'Sora'),
            ),
            backgroundColor: AppTheme.accent,
            duration: const Duration(seconds: 5),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${'download_error'.tr}: $e', style: const TextStyle(fontFamily: 'Sora')),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  Future<void> _sharePdf() async {
    try {
      final box = context.findRenderObject() as RenderBox?;
      final shareOrigin =
          box != null ? box.localToGlobal(Offset.zero) & box.size : null;

      final dir = await getTemporaryDirectory();
      final fileName =
          widget.fileName ?? 'Sales_Report_${widget.fromDate}_${widget.toDate}.pdf';
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(widget.pdfBytes);

      await Share.shareXFiles(
        [XFile(file.path)],
        subject: fileName,
        sharePositionOrigin: shareOrigin,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${'share_error'.tr}: $e', style: const TextStyle(fontFamily: 'Sora')),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  Future<String> _saveOnAndroid(String fileName) async {
    // Try public Downloads folder first
    try {
      final downloadDir = Directory('/storage/emulated/0/Download');
      if (await downloadDir.exists()) {
        final fullPath = '${downloadDir.path}/$fileName';
        await File(fullPath).writeAsBytes(widget.pdfBytes);
        return fullPath;
      }
    } catch (_) {}

    // Fallback: app-specific external storage
    try {
      final dirs = await getExternalStorageDirectories();
      if (dirs != null && dirs.isNotEmpty) {
        final fullPath = '${dirs.first.path}/$fileName';
        await File(fullPath).writeAsBytes(widget.pdfBytes);
        return fullPath;
      }
    } catch (_) {}

    // Last fallback: internal documents
    final dir = await getApplicationDocumentsDirectory();
    final fullPath = '${dir.path}/$fileName';
    await File(fullPath).writeAsBytes(widget.pdfBytes);
    return fullPath;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(
          widget.title ?? 'report_preview'.tr,
          style: const TextStyle(
            fontFamily: 'Sora',
            fontWeight: FontWeight.w700,
          ),
        ),
        backgroundColor: AppTheme.accent,
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Get.back(),
        ),
      ),
      body: _tempPath == null
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.accent))
          : Column(
              children: [
                Expanded(
                  child: PDFView(
                    filePath: _tempPath!,
                    enableSwipe: true,
                    swipeHorizontal: false,
                    autoSpacing: true,
                    pageFling: true,
                    onRender: (pages) {
                      setState(() {
                        _totalPages = pages ?? 0;
                        _isReady = true;
                      });
                    },
                    onViewCreated: (controller) {},
                    onPageChanged: (page, total) {
                      setState(() {
                        _currentPage = page ?? 0;
                      });
                    },
                    onError: (error) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('${'error'.tr}: $error', style: const TextStyle(fontFamily: 'Sora')),
                          backgroundColor: Colors.red,
                        ),
                      );
                    },
                  ),
                ),
                if (_isReady)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    color: Colors.grey[100],
                    child: Center(
                      child: Text(
                        '${'page_indicator'.tr} ${_currentPage + 1} ${'of'.tr} $_totalPages',
                        style: const TextStyle(
                          fontSize: 13,
                          fontFamily: 'Sora',
                          color: Colors.black54,
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      // Expanded(
                      //   child: SizedBox(
                      //     height: 50,
                      //     child: ElevatedButton.icon(
                      //       onPressed: _downloadPdf,
                      //       icon: const Icon(Icons.download,
                      //           color: Colors.white),
                      //       label: Text(
                      //         'download_pdf'.tr,
                      //         style: const TextStyle(
                      //           fontSize: 16,
                      //           fontWeight: FontWeight.w700,
                      //           fontFamily: 'Sora',
                      //           color: Colors.white,
                      //         ),
                      //       ),
                      //       style: ElevatedButton.styleFrom(
                      //         backgroundColor: AppTheme.accent,
                      //         shape: RoundedRectangleBorder(
                      //           borderRadius: BorderRadius.circular(10),
                      //         ),
                      //       ),
                      //     ),
                      //   ),
                      // ),
                      // const SizedBox(width: 12),
                      Expanded(
                        child: SizedBox(
                          height: 50,
                          child: ElevatedButton.icon(
                            onPressed: _sharePdf,
                            icon: const Icon(Icons.share,
                                color: Colors.white),
                            label: Text(
                              'share'.tr,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                fontFamily: 'Sora',
                                color: Colors.white,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.accent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
