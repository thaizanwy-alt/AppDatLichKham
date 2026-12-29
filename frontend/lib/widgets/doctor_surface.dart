import 'package:flutter/material.dart';

const doctorTeal = Color(0xFF006A60);
const doctorInk = Color(0xFF14333A);
const doctorMuted = Color(0xFF60767C);
const doctorBackground = Color(0xFFF3F7F7);
const doctorMint = Color(0xFFDDF2EC);

class DoctorSurface extends StatelessWidget {
  final Widget child;
  const DoctorSurface({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
    );
    return Theme(
      data: theme.copyWith(
        scaffoldBackgroundColor: doctorBackground,
        textTheme: theme.textTheme.apply(
          fontFamily: 'Roboto',
          bodyColor: doctorInk,
          displayColor: doctorInk,
        ),
        colorScheme: theme.colorScheme.copyWith(
          primary: doctorTeal,
          surface: Colors.white,
          primaryContainer: doctorMint,
          onPrimaryContainer: doctorTeal,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: doctorBackground,
          foregroundColor: doctorInk,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(
            fontFamily: 'Roboto',
            color: doctorInk,
            fontSize: 23,
            fontWeight: FontWeight.w700,
          ),
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 12),
          shape: shape,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: doctorTeal,
            foregroundColor: Colors.white,
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.all(16),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
        ),
        chipTheme: theme.chipTheme.copyWith(
          backgroundColor: Colors.white,
          selectedColor: doctorMint,
          side: BorderSide.none,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        bottomNavigationBarTheme: const BottomNavigationBarThemeData(
          backgroundColor: Colors.white,
          selectedItemColor: doctorTeal,
          unselectedItemColor: doctorMuted,
        ),
      ),
      child: child,
    );
  }
}

class DoctorIcon extends StatelessWidget {
  final String name;
  final double size;
  const DoctorIcon(this.name, {super.key, this.size = 24});
  @override
  Widget build(BuildContext context) =>
      ImageIcon(AssetImage('assets/doctor/$name.png'), size: size);
}
