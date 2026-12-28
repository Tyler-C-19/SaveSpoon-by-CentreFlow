import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../listings/domain/listing.dart';
import '../../../listings/presentation/widgets/listing_image.dart';
import '../../domain/stall_photo.dart';

// A stall's photos as a row of 3 small pictures (empty places stay blank).
// Used in the vendor pane, where [onTap] opens the stall page, and on My Profile.
class StallPhotoThumbnails extends StatelessWidget {
  const StallPhotoThumbnails({super.key, required this.photos, this.onTap});

  final List<StallPhoto> photos;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      key: const ValueKey('stall-photo-thumbnails'),
      children: [
        for (var i = 0; i < StallPhoto.max; i++) ...[
          if (i > 0) const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: i < photos.length
                ? AspectRatio(
                    aspectRatio: Listing.photoAspect,
                    // A thin edge so a light photo doesn't melt into the card.
                    child: DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        child: Material(
                          type: MaterialType.transparency,
                          child: Semantics(
                            label: onTap == null
                                ? 'Stall photo ${i + 1}'
                                : 'Stall photo ${i + 1}, open the stall page',
                            button: onTap != null,
                            child: InkWell(
                              onTap: onTap,
                              child: ExcludeSemantics(
                                child: ListingImage(
                                  url: photos[i].thumbUrl,
                                  category: null,
                                  iconSize: 24,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ],
    );
  }
}
