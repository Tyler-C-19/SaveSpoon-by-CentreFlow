import 'package:flutter/widgets.dart';

import '../../../../core/utils/large_text.dart';

// Icons grow with the body text, never below their normal size and never past
// the shared cap, so they keep pace with large font sizes.
double iconScale(BuildContext context) => LargeText.iconScale(context);
