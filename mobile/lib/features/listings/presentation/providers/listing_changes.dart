import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../../core/widgets/auto_refresh.dart';

class ListingChanges extends ChangeNotifier {
  void markChanged() => notifyListeners();
}

// A vendor screen that reloads at once when its listings change elsewhere,
// such as SaveSpoon removing one, instead of waiting for its next refresh.
mixin ReloadOnListingChanges<T extends StatefulWidget> on AutoRefresh<T> {
  ListingChanges? _changes;

  void _changed() {
    if (mounted) autoRefresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final changes = Provider.of<ListingChanges?>(context, listen: false);
    if (changes == _changes) return;
    _changes?.removeListener(_changed);
    _changes = changes?..addListener(_changed);
  }

  @override
  void dispose() {
    _changes?.removeListener(_changed);
    super.dispose();
  }
}
