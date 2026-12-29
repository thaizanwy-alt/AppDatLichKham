import 'appointment_pdf_screen.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

int scheduleAppointmentId(Map<String, dynamic> schedule) =>
    int.tryParse(
      (schedule['appointmentId'] ?? schedule['id']).toString().replaceFirst(
        'BN-',
        '',
      ),
    ) ??
    0;

Future<void> downloadAppointmentPdf(BuildContext context, int id) async {
  await Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => AppointmentPdfScreen(appointmentId: id)),
  );
}

Future<void> savePdfBytes(int id, Uint8List bytes) =>
    _savePdf('Phiếu hẹn-$id', bytes);
Future<void> saveAiPdfBytes(int id, Uint8List bytes) =>
    _savePdf('Báo cáo AI-$id', bytes);
Future<void> saveVersionPdf(int id, int version, Uint8List bytes) =>
    _savePdf('Kết quả khám-$id-V$version', bytes);
Future<void> saveResultPdfBytes(int id, Uint8List bytes) =>
    _savePdf('Kết quả khám-$id', bytes);
Future<void> _savePdf(String name, Uint8List bytes) async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux) {
    await FileSaver.instance.saveFile(
      name: name,
      bytes: bytes,
      fileExtension: 'pdf',
      mimeType: MimeType.pdf,
    );
  } else {
    await FileSaver.instance.saveAs(
      name: name,
      bytes: bytes,
      fileExtension: 'pdf',
      mimeType: MimeType.pdf,
    );
  }
}

class PdfDownloadButton extends StatelessWidget {
  final VoidCallback? onClosed;
  final String label;
  final int appointmentId;
  final Future<Uint8List> Function(int)? load;
  final Future<void> Function(int, Uint8List)? save;
  final Widget Function(Uint8List)? render;
  const PdfDownloadButton({
    super.key,
    required this.appointmentId,
    this.label = 'Xem phiếu PDF',
    this.onClosed,
    this.load,
    this.save,
    this.render,
  });
  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () async {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AppointmentPdfScreen(
            appointmentId: appointmentId,
            load: load,
            save: save,
            render: render,
          ),
        ),
      );
      if (context.mounted) onClosed?.call();
    },
    icon: const Icon(Icons.picture_as_pdf),
    label: Text(label),
  );
}
