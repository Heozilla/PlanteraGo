import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Màn hình tạm sau splash — các tính năng lịch trình sẽ được thêm sau.
class HomePlaceholder extends StatelessWidget {
  const HomePlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('PlanteraGo')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Image.asset('assets/images/app_icon.png', width: 96),
              ),
              const SizedBox(height: 20),
              Text(
                'Lịch trình nhóm của bạn sẽ xuất hiện ở đây',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              const Text(
                'Sắp ra mắt',
                style: TextStyle(color: AppColors.blue, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
