import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

// The light green behind every listing and stall photo.
class PhotoBackdrop extends StatelessWidget {
  const PhotoBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      key: ValueKey('photo-backdrop'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primaryPale, AppColors.primarySoft],
        ),
      ),
    );
  }
}
