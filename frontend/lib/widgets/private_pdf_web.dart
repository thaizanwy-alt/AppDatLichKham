import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

/// Only authenticated in-memory bytes enter the browser's built-in viewer.
/// Each document owns one object URL, revoked as soon as it leaves the tree.
class PlatformPdf extends StatefulWidget {
  const PlatformPdf({super.key, required this.bytes, required this.reload});
  final Uint8List bytes;
  final Future<void> Function() reload;
  @override
  State<PlatformPdf> createState() => _PlatformPdfState();
}

class _PlatformPdfState extends State<PlatformPdf> {
  String? _url;
  bool _failed = false;
  bool _inlineSupported = true;
  @override
  void initState() {
    super.initState();
    final bytes = widget.bytes;
    if (bytes.length < 8 ||
        String.fromCharCodes(bytes.take(5)) != '%PDF-') {
      _failed = true;
      return;
    }
    final blob = web.Blob(
      [bytes.toJS].toJS,
      web.BlobPropertyBag(type: 'application/pdf'),
    );
    _url = web.URL.createObjectURL(blob);
    _inlineSupported = web.window.navigator.pdfViewerEnabled;
  }

  @override
  void dispose() {
    if (_url case final url?) web.URL.revokeObjectURL(url);
    super.dispose();
  }

  void _openExternal() {
    final url = _url;
    if (url == null) return;
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..target = '_blank'
      ..rel = 'noopener noreferrer'
      ..download = 'medai-document.pdf';
    web.document.body?.appendChild(anchor);
    anchor.click();
    anchor.remove();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Không hiển thị được tệp. Hãy kiểm tra trình đọc PDF của trình duyệt.',
            ),
            TextButton(onPressed: widget.reload, child: const Text('Thử lại')),
          ],
        ),
      );
    }
    if (!_inlineSupported) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              const Text(
                'Trình duyệt di động không hỗ trợ xem PDF nhúng trực tiếp.',
                textAlign: TextAlign.center,
              ),
              FilledButton.icon(
                onPressed: _openExternal,
                icon: const Icon(Icons.open_in_new),
                label: const Text('Mở hoặc tải phiếu PDF'),
              ),
            ],
          ),
        ),
      );
    }
    return HtmlElementView.fromTagName(
      tagName: 'iframe',
      onElementCreated: (element) {
        final frame = element as web.HTMLIFrameElement;
        frame.title = 'Xem PDF riêng tư';
        frame.style
          ..border = '0'
          ..width = '100%'
          ..height = '100%';
        frame.onError.first.then((_) {
          if (mounted) setState(() => _failed = true);
        });
        frame.src = '$_url#view=FitH';
      },
    );
  }
}
