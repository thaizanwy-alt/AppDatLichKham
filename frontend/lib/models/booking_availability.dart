import 'booking_time.dart';

String bookingDate(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
String slotEnd(String time) {
  final parts = time.split(':').map(int.parse).toList();
  final minutes = parts[0] * 60 + parts[1] + 15;
  return '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
}

class BookingChoice {
  final int doctorId;
  final String doctorName, time;
  final DateTime day;
  const BookingChoice(this.doctorId, this.doctorName, this.day, this.time);
  String get instant => bookingInstant(day, time);
  String get label =>
      '$doctorName\n${day.day.toString().padLeft(2, '0')}/${day.month.toString().padLeft(2, '0')}/${day.year} · $time–${slotEnd(time)}';
}

class BookingAvailability {
  final String date;
  final List<Map<String, dynamic>> doctors, periods;
  BookingAvailability.fromJson(Map<String, dynamic> json)
    : date = json['date'] as String,
      doctors = (json['doctors'] as List)
          .map((d) => Map<String, dynamic>.from(d as Map))
          .toList(),
      periods = (json['periods'] as List)
          .map((d) => Map<String, dynamic>.from(d as Map))
          .toList() {
    if (json['slotMinutes'] != 15)
      throw const FormatException('Unsupported booking duration');
  }
  String status(int doctorId, String time) {
    for (final doctor in doctors) {
      if (doctor['id'] == doctorId) {
        for (final slot in doctor['slots'] as List) {
          if (slot['time'] == time) return slot['status'] as String;
        }
      }
    }
    return 'no_shift';
  }

  bool contains(BookingChoice choice) =>
      date == bookingDate(choice.day) &&
      status(choice.doctorId, choice.time) == 'free';
  bool visibleTime(String time, String period, String? from, String? to) {
    final matches =
        period == 'all' ||
        periods.any(
          (p) =>
              p['id'] == period &&
              time.compareTo(p['start'] as String) >= 0 &&
              slotEnd(time).compareTo(p['end'] as String) <= 0,
        );
    return matches &&
        (from == null || time.compareTo(from) >= 0) &&
        (to == null || slotEnd(time).compareTo(to) <= 0);
  }
}
