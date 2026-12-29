import 'package:flutter/material.dart';

const patientTeal = Color(0xFF006A60);
const patientBackground = Color(0xFFF4F8F7);
const patientInk = Color(0xFF132D34);
const patientMuted = Color(0xFF476066);
const patientMint = Color(0xFFD7EFE8);
const patientBorder = Color(0xFFCDDEDB);
const clinicDemoImage = 'assets/patient/clinic-demo.png';

class PatientSurface extends StatelessWidget {
  final Widget child;
  const PatientSurface({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.apply(
          fontFamily: 'Roboto',
          bodyColor: patientInk,
          displayColor: patientInk,
        ),
        colorScheme: theme.colorScheme.copyWith(
          primary: patientTeal,
          surface: Colors.white,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
      ),
      child: child,
    );
  }
}

class PatientPaper extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const PatientPaper({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
  });

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: patientBorder),
      borderRadius: BorderRadius.circular(15),
    ),
    child: Padding(padding: padding, child: child),
  );
}

class PatientSkeleton extends StatelessWidget {
  final List<double> heights;
  const PatientSkeleton({super.key, required this.heights});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Đang tải nội dung',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        for (final height in heights)
          Container(
            height: height,
            decoration: BoxDecoration(
              color: const Color(0xFFDFE9E7),
              borderRadius: BorderRadius.circular(15),
            ),
          ),
      ],
    ),
  );
}

class MedAiMark extends StatelessWidget {
  final double size;
  const MedAiMark({super.key, required this.size});

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .2),
    child: Image.asset('assets/brand/medai.png', width: size, height: size),
  );
}

class MedAiStartup extends StatelessWidget {
  const MedAiStartup({super.key});

  @override
  Widget build(BuildContext context) => PatientSurface(
    child: Scaffold(
      backgroundColor: patientBackground,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, bounds) => SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  children: [
                    SizedBox(height: (bounds.maxHeight * .28).clamp(24, 235)),
                    const MedAiMark(size: 70),
                    const SizedBox(height: 16),
                    Text(
                      'MedAI',
                      style: Theme.of(context).textTheme.headlineLarge
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text('Phòng khám thông minh'),
                    const SizedBox(height: 8),
                    const Text(
                      'Đang xác minh phiên…',
                      style: TextStyle(color: patientTeal),
                    ),
                    SizedBox(height: (bounds.maxHeight * .08).clamp(20, 74)),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: const AspectRatio(
                        aspectRatio: 2.05,
                        child: Image(
                          image: AssetImage(clinicDemoImage),
                          fit: BoxFit.cover,
                          excludeFromSemantics: true,
                        ),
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
