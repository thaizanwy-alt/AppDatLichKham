import 'dart:typed_data';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';
import 'api_error.dart';

class PlatformPdf extends StatefulWidget {
  final Uint8List bytes;
  final VoidCallback reload;
  const PlatformPdf({super.key, required this.bytes, required this.reload});
  @override
  State<PlatformPdf> createState() => PlatformPdfState();
}

class PlatformPdfState extends State<PlatformPdf> {
  PdfControllerPinch? _controller;
  PdfDocument? _document;
  String? _error;
  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      // Android's pdfx openData uses applicationContext.cacheDir, never a
      // public download directory. User save is a separate explicit operation.
      final document = await PdfDocument.openData(widget.bytes);
      if (!mounted) {
        await document.close();
        return;
      }
      setState(() {
        _document = document;
        _controller = PdfControllerPinch(document: Future.value(document));
      });
    } catch (_) {
      if (mounted)
        setState(
          () => _error =
              'Không mở được PDF trên thiết bị này. Hãy quay lại và tải lại.',
        );
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    final document = _document;
    if (document != null && !document.isClosed)
      unawaited(document.close().catchError((_) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null)
      return ApiErrorPanel(message: _error!, retry: widget.reload);
    final controller = _controller;
    if (controller == null)
      return const Center(child: CircularProgressIndicator());
    return Column(
      children: [
        PdfPageNumber(
          controller: controller,
          builder: (_, loadingState, page, pages) =>
              Text('Trang $page / ${pages ?? '…'}'),
        ),
        Expanded(
          child: PdfViewPinch(
            controller: controller,
            scrollDirection: Axis.vertical,
            builders: PdfViewPinchBuilders<DefaultBuilderOptions>(
              options: const DefaultBuilderOptions(),
              errorBuilder: (_, _) => ApiErrorPanel(
                message: 'Không hiển thị được PDF.',
                retry: widget.reload,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
