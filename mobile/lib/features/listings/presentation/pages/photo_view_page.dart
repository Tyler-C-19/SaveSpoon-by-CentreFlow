import 'package:flutter/material.dart';

import '../widgets/listing_image.dart';

// A listing photo on its own, full screen, with pinch to zoom.
class PhotoViewPage extends StatelessWidget {
  const PhotoViewPage({super.key, required this.url, required this.title});

  final String url;
  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: colors.inverseSurface,
      appBar: AppBar(
        backgroundColor: colors.inverseSurface,
        foregroundColor: colors.onInverseSurface,
        // A long name gets two lines in a slightly smaller size, with room
        // made in the bar for them.
        toolbarHeight:
            MediaQuery.textScalerOf(context).scale(2 * 22) + 16 > kToolbarHeight
            ? MediaQuery.textScalerOf(context).scale(2 * 22) + 16
            : kToolbarHeight,
        title: Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(color: colors.onInverseSurface),
        ),
      ),
      body: SafeArea(
        child: InteractiveViewer(
          minScale: 1,
          maxScale: 4,
          child: Center(
            child: Image(
              image: listingPhotoProvider(url),
              key: const ValueKey('full-photo'),
              fit: BoxFit.contain,
              loadingBuilder: (context, child, progress) => progress == null
                  ? child
                  : CircularProgressIndicator(color: colors.onInverseSurface),
              errorBuilder: (_, _, _) => Text(
                "Couldn't load this photo.",
                style: TextStyle(color: colors.onInverseSurface),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> openPhotoView(BuildContext context, String url, String title) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhotoViewPage(url: url, title: title),
      ),
    );
