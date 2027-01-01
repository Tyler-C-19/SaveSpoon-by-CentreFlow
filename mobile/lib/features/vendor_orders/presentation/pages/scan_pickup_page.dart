import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/info_box.dart';
import '../../../../core/widgets/page_app_bar.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../orders/domain/pickup_link.dart';
import '../../../orders/presentation/widgets/fold_switcher.dart';
import '../../data/vendor_order_repository.dart';
import '../../domain/order_group.dart';
import '../widgets/pickup_sheet.dart';
import '../widgets/today_summary.dart' show SizeFadeSwitcher;
import '../widgets/vendor_layout.dart';
import 'vendor_order_details_page.dart';
import '../../../../core/widgets/dialog_buttons.dart';

// The characters a pickup code is made from (backend pickupCodeService.js):
// no 0/O, 1/I/L, 2/Z, 5/S, 6/G or 8/B.
const String pickupCodeAlphabet = 'ACDEFHJKMNPQRTUVWXY3479';

const String notPickupQr = "This isn't a SaveSpoon pickup QR.";

const String typeCodeHint =
    "The 6 letters and numbers under the customer's QR.";

// Why the camera can't scan, shown above the typed code entry in the same
// note as Notification Settings uses when notifications are off: Turn On
// asks again, and once Android stops asking, Open Settings.
enum CameraProblem {
  denied(
    'The camera is off for SaveSpoon on this phone. You can still type the '
        "customer's code.",
    'Turn On',
  ),
  // Still refused after Turn On or Settings: Android no longer asks.
  blocked(
    'The camera is still off. Open Settings and turn on the camera for '
        'SaveSpoon.',
    'Open Settings',
  ),
  unavailable(
    "This phone's camera isn't available. Type the customer's code instead.",
    null,
  );

  const CameraProblem(this.message, this.action);

  final String message;
  final String? action;
}

// What the page tells the camera view: [onScan] gets the text of each QR it
// reads, [unavailable] builds what shows when the camera can't be used, a
// new [attempt] asks it to try the camera again, while [active] is false
// (typing a code) the camera is off, while [frozen] (a popup or the pickup
// sheet shows) the picture stays still, and [found] turns the aiming frame
// green with a tick. [onRefused] hears when a new attempt was refused.
class PickupCamera {
  const PickupCamera({
    required this.onScan,
    required this.unavailable,
    required this.attempt,
    required this.active,
    this.frozen = false,
    this.found = false,
    this.onRefused,
  });

  final ValueChanged<String> onScan;
  final Widget Function(CameraProblem problem) unavailable;
  final int attempt;
  final bool active;
  final bool frozen;
  final bool found;
  final VoidCallback? onRefused;
}

// The live camera view; tests pass a fake instead of the real camera.
typedef PickupCameraBuilder = Widget Function(
  BuildContext context,
  PickupCamera camera,
);

// Scan QR: reads the code from a customer's pickup QR, or takes it
// typed, finds the order at this stall and opens the pickup sheet to mark it
// collected right here. View Order Details opens the details over the
// scanner and comes back to the sheet. The link in the QR is never opened, so scanning
// works even if savespoon.com is down.
class ScanPickupPage extends StatefulWidget {
  const ScanPickupPage({super.key, this.camera, this.openSettings});

  final PickupCameraBuilder? camera;
  // Opens SaveSpoon's page in the phone's Settings; the same page the map
  // and notifications use.
  final Future<void> Function()? openSettings;

  // After a popup closes, the same QR is read again only after this, so one
  // left in front of the camera doesn't bring it straight back, but soon
  // enough to try again.
  static const Duration repeatGap = Duration(seconds: 1);
  // After Not Yet or a collect, the same QR waits longer: it is usually
  // still in front of the camera.
  static const Duration afterSheetGap = Duration(seconds: 3);

  @override
  State<ScanPickupPage> createState() => _ScanPickupPageState();
}

class _ScanPickupPageState extends State<ScanPickupPage> {
  bool _busy = false;
  // Each QR text and when it may be read again.
  final Map<String, DateTime> _waitUntil = {};
  // A popup or the pickup sheet shows: the picture is still and scans wait.
  bool _paused = false;
  // A SaveSpoon code was read: the frame turns green with a tick.
  bool _found = false;
  // Typing a code in place of the camera, which is off.
  bool _typing = false;
  // Goes up to empty the typed code boxes.
  int _typedClear = 0;
  String? _typedError;
  // Goes up to try the camera again (Turn On, or back from Settings).
  int _cameraTry = 0;
  // When Turn On was tapped. A refusal sooner than a person could answer
  // means Android didn't ask, so Settings opens straight away instead of
  // Turn On only swapping to Open Settings.
  DateTime? _turnOnAt;
  static const Duration _instantAnswer = Duration(milliseconds: 800);
  // A refusal after Turn On's own prompt, or after coming back from
  // Settings: only then does the note say "still off", never before
  // Settings has opened.
  bool _stillOff = false;
  // Open Settings was tapped, so coming back to the app tries the camera
  // again. Only then: asking Android for the camera briefly leaves the app
  // even when it answers "no" at once, so retrying on every return looped
  // and made the note flash.
  bool _inSettings = false;
  bool _backFromSettings = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (!_inSettings || !mounted) return;
        _inSettings = false;
        _backFromSettings = true;
        setState(_restartCamera);
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _restartCamera() => _cameraTry++;

  VendorOrderRepository get _repository => VendorOrderRepository.of(context);

  void _wait(String text, Duration gap) =>
      _waitUntil[text] = DateTime.now().add(gap);

  void _onScan(String text) {
    final until = _waitUntil[text];
    if (_busy ||
        _paused ||
        _typing ||
        (until != null && DateTime.now().isBefore(until))) {
      return;
    }
    final code = pickupCodeFromScan(text);
    if (code == null) {
      _showError(notPickupQr, title: 'Not a Pickup QR', text: text);
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _found = true;
      _paused = true;
    });
    _open(code, text: text);
  }

  // One popup per problem. Scanning waits while it shows, and the same QR
  // waits a moment after it closes. A typed code says Type Again.
  Future<void> _showError(
    String message, {
    String title = "Couldn't Open the Order",
    String? text,
    bool typed = false,
  }) async {
    setState(() {
      _paused = true;
      _found = false;
    });
    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (dialog) => AlertDialog(
        titlePadding: dialogTitlePadding(context),
        contentPadding: dialogContentPadding(context),
        key: const ValueKey('scan-error'),
        title: Text(title),
        content: ScrollEdgeFade(
          child: SingleChildScrollView(child: Text(message)),
        ),
        actions: [
          TextButton(
            key: const ValueKey('scan-error-ok'),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primaryOnTint,
              minimumSize: const Size(48, 48),
            ).merge(AppButtonStyles.popupText),
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(
              typed ? 'Type Again' : 'Scan Again',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (text != null) _wait(text, ScanPickupPage.repeatGap);
    setState(() => _paused = false);
  }

  // Finds the order for [code] and opens the pickup sheet. A typed code's
  // problem is returned for the code page to show; a scanned one pops up.
  Future<String?> _open(String code, {String? text, bool typed = false}) async {
    setState(() => _busy = true);
    final String orderId;
    final OrderGroup group;
    try {
      orderId = await _repository.findByCode(code);
      group = await _repository.fetchGroup(orderId);
    } on ApiException catch (e) {
      if (!mounted) return null;
      setState(() => _busy = false);
      if (typed && _typing) {
        setState(() => _paused = false);
        return e.message;
      }
      await _showError(e.message, text: text, typed: typed);
      return null;
    }
    if (!mounted) return null;
    setState(() {
      _busy = false;
      _paused = true;
    });
    FocusManager.instance.primaryFocus?.unfocus();
    var shown = group;
    PickupSheetResult result;
    while (true) {
      result = await showPickupSheet(
        context,
        group: shown,
        repository: _repository,
      );
      if (!mounted) return null;
      if (result != PickupSheetResult.viewOrder) break;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VendorOrderDetailsPage(orderId: orderId),
        ),
      );
      if (!mounted) return null;
      try {
        shown = await _repository.fetchGroup(orderId);
      } on ApiException {
        result = PickupSheetResult.notYet;
        break;
      }
      if (!mounted) return null;
      if (shown.collectable.isEmpty) {
        // Collected (or cancelled) on the details page: back to scanning.
        result = PickupSheetResult.collected;
        break;
      }
    }
    if (text != null) _wait(text, ScanPickupPage.afterSheetGap);
    setState(() {
      _found = false;
      _paused = false;
      if (result == PickupSheetResult.collected) {
        // Back to the camera for the next customer.
        _typing = false;
      } else {
        _typedClear++;
      }
    });
    return null;
  }

  Future<void> _submitTyped(String code) async {
    setState(() => _typedError = null);
    final problem = await _open(code, typed: true);
    if (!mounted) return;
    setState(() {
      _typedError = problem;
      if (problem != null) _typedClear++;
    });
  }

  void _setTyping(bool typing) {
    if (_busy) return;
    setState(() {
      _typing = typing;
      _typedError = null;
      _typedClear++;
    });
  }

  void _openSettings() {
    _inSettings = true;
    final open = widget.openSettings ?? Geolocator.openAppSettings;
    open();
  }

  // The camera was refused again.
  void _refused() {
    if (!mounted) return;
    final asked = _turnOnAt;
    _turnOnAt = null;
    if (asked != null) {
      if (DateTime.now().difference(asked) < _instantAnswer) {
        // Android didn't ask: straight to Settings, the note unchanged
        // until the vendor comes back.
        _openSettings();
      } else {
        setState(() => _stillOff = true);
      }
      return;
    }
    if (_backFromSettings) {
      _backFromSettings = false;
      setState(() => _stillOff = true);
    }
  }

  Widget _unavailable(CameraProblem problem) {
    final shown = problem == CameraProblem.denied && _stillOff
        ? CameraProblem.blocked
        : problem;
    return _ShowsWhile(
      onShown: _setCameraOff,
      child: _CameraProblemPanel(
        problem: shown,
        busy: _busy,
        clearCount: _typedClear,
        onCode: (code) async {
          await _open(code, typed: true);
          // After the error popup the boxes empty for the next try.
          if (mounted) setState(() => _typedClear++);
        },
        onAction: switch (shown) {
          CameraProblem.denied => () => setState(() {
            _turnOnAt = DateTime.now();
            _restartCamera();
          }),
          CameraProblem.blocked => _openSettings,
          CameraProblem.unavailable => null,
        },
      ),
    );
  }

  // The camera note is showing, with its own code boxes: the footer's Type
  // Code would only open a second way to type, so it goes.
  bool _cameraOff = false;

  void _setCameraOff(bool off) {
    if (!off && _typing) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && off != _cameraOff) setState(() => _cameraOff = off);
    });
  }

  @override
  Widget build(BuildContext context) {
    final camera = widget.camera ?? _realCamera;
    final still = MediaQuery.disableAnimationsOf(context);
    return PopScope(
      // Back while typing goes back to the camera.
      canPop: !_typing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _setTyping(false);
      },
      child: Scaffold(
        // The keyboard covers the bottom instead of squeezing the page, so
        // nothing jumps when it opens or closes.
        resizeToAvoidBottomInset: false,
        appBar: pageAppBar(context, title: 'Scan Pickup QR'),
        // The code page covers the camera and the footer, which keep their
        // sizes, so switching only fades.
        body: Stack(
          fit: StackFit.expand,
          children: [
            Column(
              children: [
                Expanded(
                  child: camera(
                    context,
                    PickupCamera(
                      onScan: _onScan,
                      unavailable: _unavailable,
                      attempt: _cameraTry,
                      active: !_typing,
                      frozen: _paused,
                      found: _found,
                      onRefused: _refused,
                    ),
                  ),
                ),
                ValueListenableBuilder<bool?>(
                  valueListenable: _cameraWorks,
                  builder: (context, works, footer) => FoldSwitcher(
                    child:
                        _cameraOff || (widget.camera == null && works != true)
                        ? const SizedBox(
                            key: ValueKey('scan-no-footer'),
                            width: double.infinity,
                          )
                        : ExcludeFocus(
                            key: const ValueKey('scan-footer'),
                            excluding: _typing,
                            child: _ScanFooter(
                              busy: _busy,
                              onTypeCode: () => _setTyping(true),
                            ),
                          ),
                  ),
                ),
              ],
            ),
            IgnorePointer(
              ignoring: !_typing,
              child: AnimatedOpacity(
                opacity: _typing ? 1 : 0,
                duration: still || _typing
                    ? Duration.zero
                    : const Duration(milliseconds: 280),
                curve: Curves.easeInOut,
                child: ColoredBox(color: Theme.of(context).colorScheme.surface),
              ),
            ),
            AnimatedSwitcher(
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 280),
              switchInCurve: Curves.easeInOut,
              switchOutCurve: Curves.easeInOut,
              layoutBuilder: (current, previous) => Stack(
                fit: StackFit.expand,
                children: [...previous, ?current],
              ),
              child: _typing
                  ? _TypeCodeView(
                      key: const ValueKey('scan-typing'),
                      busy: _busy,
                      error: _typedError,
                      clearCount: _typedClear,
                      onCode: _submitTyped,
                      onScanInstead: _cameraOff
                          ? null
                          : () => _setTyping(false),
                    )
                  : const SizedBox.shrink(key: ValueKey('scan-camera')),
            ),
          ],
        ),
      ),
    );
  }
}

// What the camera last said while this app runs, so the next scanner opens
// straight on the note instead of the dark viewfinder while Android answers.
CameraProblem? _lastCameraProblem;
// Whether the camera has worked (true) or not (false) since the app started;
// null until it first answers. Until then nothing of the camera shows (the
// aiming frame, the footer), so a refused camera never flashes its view.
final ValueNotifier<bool?> _cameraWorks = ValueNotifier(null);

void _markCamera(bool works) {
  if (_cameraWorks.value == works) return;
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => _cameraWorks.value = works,
  );
}

Widget _realCamera(BuildContext context, PickupCamera camera) =>
    _LiveCamera(camera: camera);

class _LiveCamera extends StatefulWidget {
  const _LiveCamera({required this.camera});

  final PickupCamera camera;

  @override
  State<_LiveCamera> createState() => _LiveCameraState();
}

class _LiveCameraState extends State<_LiveCamera> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );

  // A dark layer over a still picture. Going live, the camera starts under
  // it and it fades away, so the jump from the still frame to the moving
  // one doesn't show.
  bool _dimmed = false;
  int _resumes = 0;

  @override
  void didUpdateWidget(_LiveCamera old) {
    super.didUpdateWidget(old);
    final now = widget.camera;
    if (!now.active && old.camera.active) {
      _run(_controller.stop);
    } else if (now.active && now.attempt != old.camera.attempt) {
      _retry();
    } else if (now.active && !old.camera.active) {
      _run(_controller.start);
    } else if (now.frozen && !old.camera.frozen) {
      // The last picture stays while a popup or the sheet shows.
      _resumes++;
      setState(() => _dimmed = true);
      _run(_controller.pause);
    } else if (!now.frozen && old.camera.frozen) {
      _resume();
    }
  }

  Future<void> _resume() async {
    final resume = ++_resumes;
    // Starting a refused camera makes Android ask for it again.
    final refused =
        _controller.value.error?.errorCode ==
        MobileScannerErrorCode.permissionDenied;
    if (!refused) await _run(_controller.start);
    await _undim(resume);
  }

  // A few frames for the moving picture to arrive under the layer, then a
  // slow fade.
  Future<void> _undim(int resume) async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (mounted && resume == _resumes) setState(() => _dimmed = false);
  }

  // Turn On or back from Settings: the note stays until there is an answer,
  // so it doesn't flick to the dark camera and back before Settings opens.
  bool _retrying = false;
  CameraProblem? _shownProblem;
  // The camera has started or failed at least once on this page.
  bool _answered = false;
  // The cover now showing, for the switch between covers below.
  Key? _coverKey;

  Future<void> _retry() async {
    _retrying = true;
    final resume = ++_resumes;
    setState(() => _dimmed = true);
    await _run(_controller.start);
    _retrying = false;
    if (!mounted) return;
    setState(() {});
    _undim(resume);
    final error = _controller.value.error;
    if (error?.errorCode == MobileScannerErrorCode.permissionDenied) {
      widget.camera.onRefused?.call();
    }
  }

  // Problems show through the controller's state, below.
  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on MobileScannerException {
      return;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    // Dark while the camera starts or is off, like a viewfinder, so the
    // picture appears out of black instead of popping in over white, also
    // when coming back from Settings.
    final blank = ColoredBox(color: colors.scrim);
    return Stack(
      fit: StackFit.expand,
      children: [
        // Under the camera too: its picture is see-through until the first
        // frame arrives, which showed the white page for a moment.
        blank,
        _scanner(blank),
        IgnorePointer(
          child: AnimatedOpacity(
            opacity: _dimmed ? 0.45 : 0,
            duration: still
                ? Duration.zero
                : Duration(milliseconds: _dimmed ? 200 : 700),
            curve: Curves.easeInOut,
            child: blank,
          ),
        ),
        // The aiming frame, over the dark layer so the green tick stays
        // bright.
        IgnorePointer(
          child: ValueListenableBuilder<bool?>(
            valueListenable: _cameraWorks,
            builder: (context, works, frame) => AnimatedOpacity(
              opacity: works == true ? 1 : 0,
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 300),
              child: frame,
            ),
            child: ScanFrame(found: widget.camera.found),
          ),
        ),
        // Starting, off or refused: a cover over the camera, faded in and
        // out so coming back from Settings or Type Code isn't abrupt.
        ValueListenableBuilder<MobileScannerState>(
          valueListenable: _controller,
          builder: (context, state, _) {
            final error = state.error;
            final active = widget.camera.active;
            final live = (state.isRunning || widget.camera.frozen) && active;
            final CameraProblem? said = error == null
                ? null
                : (error.errorCode == MobileScannerErrorCode.permissionDenied
                      ? CameraProblem.denied
                      : CameraProblem.unavailable);
            if (said != null || state.isRunning) _answered = true;
            if (said != null) {
              _lastCameraProblem = said;
              _markCamera(false);
            }
            if (state.isRunning && active) {
              _lastCameraProblem = null;
              _markCamera(true);
            }
            final CameraProblem? problem =
                said ??
                (_retrying && !live
                    ? _shownProblem
                    : (!_answered && !live ? _lastCameraProblem : null));
            if (live) _shownProblem = null;
            if (problem != null) _shownProblem = problem;
            final Widget cover;
            if (problem != null && active) {
              cover = KeyedSubtree(
                key: const ValueKey('camera-problem'),
                child: ColoredBox(
                  color: colors.surface,
                  child: widget.camera.unavailable(problem),
                ),
              );
            } else if (live) {
              cover = const SizedBox.shrink(key: ValueKey('camera-live'));
            } else {
              // Starting, or not answered yet: the viewfinder is ready
              // before the picture is.
              cover = KeyedSubtree(
                key: ValueKey(
                  !_answered && _cameraWorks.value == null
                      ? 'camera-unknown'
                      : 'camera-off',
                ),
                child: CameraStartingCover(showText: active),
              );
            }
            _coverKey = cover.key;
            if (still) return cover;
            return AnimatedSwitcher(
              duration: const Duration(milliseconds: 400),
              switchInCurve: Curves.easeInOut,
              switchOutCurve: Curves.easeInOut,
              // The note fades in over a dark layer that stays solid, so the
              // aiming frame under it never shows through.
              transitionBuilder: (child, animation) =>
                  (child.key == const ValueKey('camera-off') ||
                          child.key == const ValueKey('camera-unknown')) &&
                      _coverKey == const ValueKey('camera-problem')
                  ? child
                  : FadeTransition(opacity: animation, child: child),
              // Each cover fills the camera's space, from the top, so the
              // note doesn't sit in the middle.
              layoutBuilder: (current, previous) => Stack(
                fit: StackFit.expand,
                children: [...previous, ?current],
              ),
              child: cover,
            );
          },
        ),
      ],
    );
  }

  // Only QRs inside the aiming square are read, so with two QRs in view
  // the one aimed at wins. The window matches ScanFrame's square, a little
  // larger so a QR at its edge still counts.
  Widget _scanner(Widget blank) {
    return LayoutBuilder(
      builder: (context, box) => MobileScanner(
        controller: _controller,
        scanWindow: _window(box.biggest),
        onDetect: (capture) {
          for (final barcode in capture.barcodes) {
            final text = barcode.rawValue;
            if (text != null) widget.camera.onScan(text);
          }
        },
        placeholderBuilder: (_) => blank,
        errorBuilder: (_, _) => blank,
      ),
    );
  }

  static Rect _window(Size size) {
    final side = math.min(
      size.width * ScanFrame.widthShare * 1.1,
      size.shortestSide,
    );
    return Rect.fromCenter(
      center: size.center(Offset.zero),
      width: side,
      height: side,
    );
  }
}

// What the scanner shows before the camera's picture: the dark viewfinder
// with its aiming square, so the page looks ready from its first frame.
// "Starting camera…" fades in only when the camera is slow to answer.
class CameraStartingCover extends StatefulWidget {
  const CameraStartingCover({super.key, this.showText = true});

  static const Duration textDelay = Duration(milliseconds: 300);
  static const String text = 'Starting camera…';

  final bool showText;

  @override
  State<CameraStartingCover> createState() => _CameraStartingCoverState();
}

class _CameraStartingCoverState extends State<CameraStartingCover> {
  Timer? _timer;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(CameraStartingCover.textDelay, () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = _slow && widget.showText;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: theme.colorScheme.scrim),
        const ScanFrame(found: false),
        Align(
          alignment: const Alignment(0, 0.72),
          child: AnimatedOpacity(
            key: const ValueKey('camera-starting-text'),
            opacity: shown ? 1 : 0,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 300),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Spins only once shown, so nothing runs while hidden.
                  SizedBox.square(
                    dimension: LargeText.icon(context, 20),
                    child: shown
                        ? CircularProgressIndicator(
                            strokeWidth: 2,
                            color: theme.colorScheme.onPrimary,
                          )
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    CameraStartingCover.text,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// The square to aim the QR at, with the picture around it greyed out; only
// QRs inside it are read. While
// waiting its corners breathe and a soft line sweeps down; when a code is
// read they close in, turn green and a tick pops up. Still, with reduced
// motion.
class ScanFrame extends StatefulWidget {
  const ScanFrame({super.key, required this.found});

  // The square's width as a share of the camera area's.
  static const double widthShare = 0.65;

  final bool found;

  @override
  State<ScanFrame> createState() => _ScanFrameState();
}

class _ScanFrameState extends State<ScanFrame> with TickerProviderStateMixin {
  late final AnimationController _idle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  late final AnimationController _hit = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    value: widget.found ? 1 : 0,
  );
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) {
      _idle.stop();
    } else if (!_idle.isAnimating && !widget.found) {
      _idle.repeat();
    }
  }

  @override
  void didUpdateWidget(ScanFrame old) {
    super.didUpdateWidget(old);
    if (widget.found == old.found) return;
    if (widget.found) {
      _idle.stop();
      _still ? _hit.value = 1 : _hit.forward();
    } else {
      _still ? _hit.value = 0 : _hit.reverse();
      if (!_still) _idle.repeat();
    }
  }

  @override
  void dispose() {
    _idle.dispose();
    _hit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // Outside the square the picture is greyed out, so the square is where
    // to aim. The cut-out follows the square as it breathes and
    // closes in.
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedBuilder(
          animation: Listenable.merge([_idle, _hit]),
          builder: (context, _) => CustomPaint(
            key: const ValueKey('scan-shade'),
            painter: _ShadePainter(
              scale: _FramePainter.scaleAt(
                _idle.value,
                Curves.easeOutBack.transform(_hit.value),
              ),
              color: colors.scrim.withValues(alpha: 0.55),
            ),
          ),
        ),
        _square(colors),
      ],
    );
  }

  Widget _square(ColorScheme colors) {
    return Center(
      child: FractionallySizedBox(
        widthFactor: ScanFrame.widthShare,
        child: AspectRatio(
          aspectRatio: 1,
          child: AnimatedBuilder(
            animation: Listenable.merge([_idle, _hit]),
            builder: (context, _) {
              final hit = Curves.easeOutBack.transform(_hit.value);
              return CustomPaint(
                key: const ValueKey('scan-frame'),
                painter: _FramePainter(
                  idle: _idle.value,
                  hit: hit,
                  aim: colors.onPrimary,
                  found: colors.primary,
                ),
                child: Center(
                  child: Transform.scale(
                    scale: hit.clamp(0, 1.2),
                    child: Opacity(
                      opacity: _hit.value,
                      child: Container(
                        key: const ValueKey('scan-found-tick'),
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: colors.primary,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.check_rounded,
                          size: 44,
                          color: colors.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  const _FramePainter({
    required this.idle,
    required this.hit,
    required this.aim,
    required this.found,
  });

  final double idle;
  final double hit;
  final Color aim;
  final Color found;

  // How big the square is drawn: it breathes while aiming and closes in on
  // a hit. The shade's cut-out uses the same.
  static double scaleAt(double idle, double hit) {
    final breathe = math.sin(idle * 2 * math.pi) * 0.015 * (1 - hit);
    return 1 + breathe - 0.06 * hit;
  }

  // Each corner's rounding, as a share of the square's side.
  static const double cornerShare = 0.06;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final scale = scaleAt(idle, hit);
    final rect = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: side * scale,
      height: side * scale,
    );
    final color = Color.lerp(aim, found, hit.clamp(0, 1))!;
    final arm = rect.width * 0.2;
    final r = rect.width * cornerShare;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    for (final (corner, dx, dy) in [
      (rect.topLeft, 1.0, 1.0),
      (rect.topRight, -1.0, 1.0),
      (rect.bottomLeft, 1.0, -1.0),
      (rect.bottomRight, -1.0, -1.0),
    ]) {
      final path = Path()
        ..moveTo(corner.dx, corner.dy + dy * arm)
        ..lineTo(corner.dx, corner.dy + dy * r)
        ..quadraticBezierTo(corner.dx, corner.dy, corner.dx + dx * r, corner.dy)
        ..lineTo(corner.dx + dx * arm, corner.dy);
      canvas.drawPath(path, paint);
    }
    // The sweep: down the square and fading at both ends; gone once found.
    if (hit < 1) {
      final t = Curves.easeInOut.transform(idle);
      final y = rect.top + rect.height * (0.08 + 0.84 * t);
      final fade = math.sin(t * math.pi) * (1 - hit);
      final line = Rect.fromLTWH(
        rect.left + arm * 0.4,
        y - 1.5,
        rect.width - arm * 0.8,
        3,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(line, const Radius.circular(2)),
        Paint()
          ..shader = LinearGradient(
            colors: [
              aim.withValues(alpha: 0),
              found.withValues(alpha: 0.9 * fade),
              aim.withValues(alpha: 0),
            ],
          ).createShader(line),
      );
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) =>
      old.idle != idle || old.hit != hit || old.aim != aim;
}

// The grey over the picture, with a clear rounded square where the frame is.
class _ShadePainter extends CustomPainter {
  const _ShadePainter({required this.scale, required this.color});

  final double scale;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // The same square ScanFrame draws: a share of the width, and never
    // taller than the camera area.
    final side =
        math.min(size.width * ScanFrame.widthShare, size.height) * scale;
    final hole = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: size.center(Offset.zero),
        width: side,
        height: side,
      ),
      Radius.circular(side * _FramePainter.cornerShare),
    );
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        Path()..addRRect(hole),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_ShadePainter old) =>
      old.scale != scale || old.color != color;
}

class _ScanFooter extends StatelessWidget {
  const _ScanFooter({required this.busy, required this.onTypeCode});

  final bool busy;
  final VoidCallback onTypeCode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.sm,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The icon level with the first line when the words wrap.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: math.max(
                    LargeText.icon(context, 20),
                    lineHeightOf(context, theme.textTheme.bodyMedium),
                  ),
                  child: Center(
                    child: SizedBox.square(
                      dimension: LargeText.icon(context, 20),
                      child: busy
                          ? const Padding(
                              padding: EdgeInsets.all(2),
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              Icons.qr_code_2,
                              size: LargeText.icon(context, 20),
                              color: theme.colorScheme.primary,
                            ),
                    ),
                  ),
                ),
                SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
                Expanded(
                  child: Text(
                    busy
                        ? 'Finding the order…'
                        : "Point the camera at the customer's pickup QR.",
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            // A small link: for a cracked or dim screen, or glare.
            TextButton.icon(
              key: const ValueKey('scan-type-code'),
              onPressed: busy ? null : onTypeCode,
              icon: LargeText.buttonLead(
                context,
                const Icon(Icons.keyboard_outlined),
              ),
              label: const Text(
                'Type Code Instead',
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Typing the code in place of the camera, not in a floating sheet that
// moves with the keyboard. Laid out from the top with the error's space
// kept, so nothing moves while a code is checked or when one is wrong.
class _TypeCodeView extends StatelessWidget {
  const _TypeCodeView({
    super.key,
    required this.busy,
    required this.error,
    required this.clearCount,
    required this.onCode,
    this.onScanInstead,
  });

  final bool busy;
  final String? error;
  final int clearCount;
  final ValueChanged<String> onCode;
  // Null while the camera is off: there is nothing to scan with.
  final VoidCallback? onScanInstead;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = this.error;
    final still = MediaQuery.disableAnimationsOf(context);
    return ColoredBox(
      color: theme.colorScheme.surface,
      child: ScrollEdgeFade(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            MediaQuery.viewInsetsOf(context).bottom + AppSpacing.lg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Type Pickup Code', style: theme.textTheme.titleMedium),
              const SizedBox(height: AppSpacing.xs),
              Text(
                typeCodeHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              PickupCodeField(
                autofocus: true,
                enabled: !busy,
                clearCount: clearCount,
                onComplete: onCode,
              ),
              const SizedBox(height: AppSpacing.md),
              // Kept at a fixed size: the spinner or the error fades in place.
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: AnimatedSwitcher(
                  duration: still
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  child: busy
                      ? const Center(
                          key: ValueKey('typed-busy'),
                          child: SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : error != null
                      ? _ErrorNote(error, key: ValueKey('typed-error-$error'))
                      : const SizedBox(
                          key: ValueKey('typed-none'),
                          width: double.infinity,
                        ),
                ),
              ),
              if (onScanInstead case final scan?) ...[
                const SizedBox(height: AppSpacing.sm),
                Center(
                  child: TextButton.icon(
                    key: const ValueKey('scan-instead'),
                    onPressed: busy ? null : scan,
                    icon: LargeText.buttonLead(
                      context,
                      const Icon(Icons.qr_code_scanner),
                    ),
                    label: const Text(
                      'Scan QR Instead',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorNote extends StatelessWidget {
  const _ErrorNote(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(
      key: const ValueKey('scan-typed-error'),
      child: InfoBox.text(
        message,
        icon: Icons.error_outline,
        tone: InfoTone.danger,
      ),
    );
  }
}

// Shown instead of the camera when it can't be used: why, Turn On or Open
// Settings, and the typed code entry right here.
class _CameraProblemPanel extends StatelessWidget {
  const _CameraProblemPanel({
    required this.problem,
    required this.busy,
    required this.clearCount,
    required this.onCode,
    this.onAction,
  });

  final CameraProblem problem;
  final bool busy;
  final int clearCount;
  final ValueChanged<String> onCode;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    return ScrollEdgeFade(
      child: SingleChildScrollView(
        key: const ValueKey('scan-camera-problem'),
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // "Off" changes to "still off": the old note closes and fades
            // as the new one opens, and the code boxes below follow.
            SizeFadeSwitcher(
              duration: still ? Duration.zero : SizeFadeSwitcher.standard,
              child: _CameraOffNote(
                key: ValueKey('scan-camera-note-${problem.name}'),
                problem: problem,
                onAction: onAction,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Type Pickup Code', style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(
              typeCodeHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textMuted,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            PickupCodeField(
              enabled: !busy,
              clearCount: clearCount,
              onComplete: onCode,
            ),
          ],
        ),
      ),
    );
  }
}

// Laid out like Notification Settings' "Notifications are off" note.
class _CameraOffNote extends StatelessWidget {
  const _CameraOffNote({super.key, required this.problem, this.onAction});

  final CameraProblem problem;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final action = problem.action;
    return InfoBox(
      key: const ValueKey('scan-camera-off'),
      icon: Icons.no_photography_outlined,
      tone: InfoTone.warning,
      textAction: true,
      action: action == null || onAction == null
          ? null
          : Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                key: const ValueKey('scan-camera-turn-on'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: onAction,
                child: Text(action, textAlign: TextAlign.center),
              ),
            ),
      child: Text(problem.message),
    );
  }
}

// Capitals only, and only the characters a code is made from.
class PickupCodeFormatter extends TextInputFormatter {
  const PickupCodeFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final kept = newValue.text
        .toUpperCase()
        .split('')
        .where(pickupCodeAlphabet.contains)
        .take(pickupCodeLength)
        .join();
    return TextEditingValue(
      text: kept,
      selection: TextSelection.collapsed(offset: kept.length),
    );
  }
}

// The keys a pickup code never uses, for the note shown when one is typed.
String get unusedCodeKeys {
  final unused = [
    for (final c in '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split(''))
      if (!pickupCodeAlphabet.contains(c)) c,
  ];
  return '${unused.sublist(0, unused.length - 1).join(', ')} or ${unused.last}';
}

// Tells [report] whether the last key typed is one a code never uses.
class _UnusedKeyWatch extends TextInputFormatter {
  _UnusedKeyWatch(this.report);

  final ValueChanged<bool> report;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.length > oldValue.text.length) {
      report(
        newValue.text
            .toUpperCase()
            .split('')
            .any((c) => !pickupCodeAlphabet.contains(c)),
      );
    }
    return newValue;
  }
}

// Keeps the text as it was while [enabled] says no.
class _WhileEnabled extends TextInputFormatter {
  _WhileEnabled(this.enabled);

  final bool Function() enabled;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => enabled() ? newValue : oldValue;
}

// Six boxes for a pickup code over one hidden text field, which calls
// [onComplete] when the sixth character is typed.
class PickupCodeField extends StatefulWidget {
  const PickupCodeField({
    super.key,
    required this.onComplete,
    this.enabled = true,
    this.autofocus = false,
    this.clearCount = 0,
  });

  static const Duration showAfterResume = Duration(milliseconds: 400);

  final ValueChanged<String> onComplete;
  // While false, typing is ignored but the field stays as it is, so the
  // keyboard doesn't drop and spring back while a code is checked.
  // Not read-only: switching that restarts the keyboard on Android.
  final bool enabled;
  final bool autofocus;
  // Going up empties the boxes for another try (after a wrong code).
  final int clearCount;

  @override
  State<PickupCodeField> createState() => _PickupCodeFieldState();
}

class _PickupCodeFieldState extends State<PickupCodeField> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();
  late final AppLifecycleListener _lifecycle;
  Timer? _show;
  // Typed into before, so emptying the boxes brings the keyboard back, such
  // as after the pickup sheet (which closes the keyboard) is closed.
  bool _used = false;
  // The last key typed is one a code never uses: a note says which those are.
  bool _unusedKey = false;

  void _setUnusedKey(bool unused) {
    if (unused != _unusedKey) setState(() => _unusedKey = unused);
  }

  @override
  void initState() {
    super.initState();
    _used = widget.autofocus;
    _focus.addListener(() {
      if (_focus.hasFocus) _used = true;
      setState(() {});
    });
    // Android hides the keyboard while the app is away but leaves the field
    // focused, so it is shown again on return. Android also hides it once
    // more as the window gets focus back, so it is shown just after that.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (!_focus.hasFocus) return;
        _show?.cancel();
        _show = Timer(PickupCodeField.showAfterResume, () {
          if (_focus.hasFocus) {
            SystemChannels.textInput.invokeMethod<void>('TextInput.show');
          }
        });
      },
    );
  }

  @override
  void didUpdateWidget(PickupCodeField old) {
    super.didUpdateWidget(old);
    if (widget.clearCount != old.clearCount) {
      _text.clear();
      _unusedKey = false;
      if (_used && !_focus.hasFocus) _focus.requestFocus();
    }
  }

  @override
  void dispose() {
    _show?.cancel();
    _lifecycle.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String value) {
    setState(() {});
    if (value.length == pickupCodeLength) widget.onComplete(value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final value = _text.text;
    final boxStyle = theme.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.w800,
      color: colors.onSurface,
    );
    // The boxes share the row's width; their height grows with the text
    // (never under 48 dp), so a large letter isn't squeezed into a small box.
    final textHeight = lineHeightOf(context, boxStyle);
    final field = Stack(
      children: [
        LayoutBuilder(
          builder: (context, box) {
            const gaps = AppSpacing.xs * 4 + AppSpacing.md;
            final width = (box.maxWidth - gaps) / pickupCodeLength;
            final height = math.max(
              48.0,
              math.max(width / 0.85, textHeight + AppSpacing.md),
            );
            return Row(
              children: [
                for (var i = 0; i < pickupCodeLength; i++) ...[
                  if (i > 0)
                    SizedBox(width: i == 3 ? AppSpacing.md : AppSpacing.xs),
                  Expanded(
                    child: Container(
                      key: ValueKey('pickup-code-box-$i'),
                      height: height,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.field,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(
                          color:
                              _focus.hasFocus &&
                                  i ==
                                      value.length.clamp(
                                        0,
                                        pickupCodeLength - 1,
                                      )
                              ? colors.primary
                              : colors.outlineVariant,
                          width: 2,
                        ),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          i < value.length ? value[i] : '',
                          style: boxStyle,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        // The field takes the taps and keys; only the boxes show.
        Positioned.fill(
          child: Opacity(
            opacity: 0,
            child: TextField(
              key: const ValueKey('pickup-code-input'),
              controller: _text,
              focusNode: _focus,
              autofocus: widget.autofocus,
              showCursor: false,
              enableInteractiveSelection: false,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.visiblePassword,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [
                _WhileEnabled(() => widget.enabled),
                _UnusedKeyWatch(_setUnusedKey),
                const PickupCodeFormatter(),
              ],
              onChanged: _changed,
              decoration: const InputDecoration(
                border: InputBorder.none,
                counterText: '',
              ),
            ),
          ),
        ),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field,
        FoldSwitcher(
          child: _unusedKey
              ? Padding(
                  key: const ValueKey('pickup-code-unused-key'),
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: IconNote(
                    icon: Icons.info_outline,
                    text: "Pickup codes don't use $unusedCodeKeys.",
                  ),
                )
              : const SizedBox(
                  key: ValueKey('pickup-code-no-note'),
                  width: double.infinity,
                ),
        ),
      ],
    );
  }
}

// Tells [onShown] when [child] comes into the page and when it leaves.
class _ShowsWhile extends StatefulWidget {
  const _ShowsWhile({required this.onShown, required this.child});

  final ValueChanged<bool> onShown;
  final Widget child;

  @override
  State<_ShowsWhile> createState() => _ShowsWhileState();
}

class _ShowsWhileState extends State<_ShowsWhile> {
  @override
  void initState() {
    super.initState();
    widget.onShown(true);
  }

  @override
  void dispose() {
    widget.onShown(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
