import 'package:flutter/material.dart';

import 'core/theme/app_colors.dart';
import 'features/home/home_placeholder.dart';
import 'features/splash/splash_screen.dart';

void main() {
  runApp(const PlanteraGoApp());
}

class PlanteraGoApp extends StatelessWidget {
  const PlanteraGoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PlanteraGo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: AppColors.blue),
        useMaterial3: true,
      ),
      home: SplashScreen(next: (_) => const HomePlaceholder()),
    );
  }
}
