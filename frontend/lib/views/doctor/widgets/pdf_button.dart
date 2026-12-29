import 'package:flutter/material.dart';
import '../../../widgets/pdf_download.dart';

class PdfButton extends StatelessWidget {
  // 🌟 ĐÃ SỬA: Nhận dữ liệu của ca khám hiện tại để phân biệt từng bệnh nhân
  final Map<String, dynamic> schedule;

  const PdfButton({super.key, required this.schedule});

  // Hàm xử lý kích hoạt app Google Drive / Trình duyệt trên máy ảo
  Future<void> _openPdfFile(BuildContext context) async {
    await downloadAppointmentPdf(context, scheduleAppointmentId(schedule));
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Đang mở PDF bệnh án của bệnh nhân: ${schedule['name']}"),
            duration: const Duration(seconds: 1),
          ),
        );

        // Gọi hàm mở PDF thực tế
        _openPdfFile(context);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.red.shade50,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.red.shade100),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.picture_as_pdf, color: Colors.red, size: 16),
            const SizedBox(width: 6),
            Text(
              "Xem hồ sơ (PDF)",
              style: TextStyle(
                color: Colors.red.shade800,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}