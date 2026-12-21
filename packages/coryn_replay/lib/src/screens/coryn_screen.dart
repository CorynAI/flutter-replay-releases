import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../configuration.dart';
import '../internal/coryn_runtime.dart';
import '../ux/coryn_ux_issue.dart';
import 'coryn_screen_arguments.dart';
import 'coryn_screen_registration.dart';

/// Records [name] as a screen while this widget is mounted. Use it for navigation that `CorynNavigatorObserver`
/// cannot see, such as custom routers.
///
/// An `IndexedStack` keeps every tab mounted, and go_router's `StatefulShellRoute.indexedStack` every tab it has
/// opened, so a `CorynScreen` in each tab stays registered: the last tab mounted stays the current screen, and a tab
/// that restricts UI captures blocks them on every tab. Name the selected tab with one `CorynScreen` keyed by the
/// selected index beside the stack, and hide private content in a tab with `CorynHide` or restrict a route pushed
/// inside it.
///
/// Its recording restrictions apply for as long as it is mounted, including while a route above covers it: a covered
/// PIN page keeps touches off on the page above (privacy over fidelity). After it leaves, its UI capture block stays
/// until native has answered every call for it. With
/// `enableUiCapturesRecording: false` UI captures are blocked in Dart from the mount; with either flag `false` Android
/// blocks touch recording once it accepted the registration, a short time after the mount (see
/// `CorynScreenRegistration.acknowledged`). With both flags `true` (the default) it restricts nothing. For restrictions
/// that follow the visible route, use `CorynNavigatorObserver.screenRecordingConfiguration` instead.
///
/// When its name, arguments, flags or the set of [ignoredUxIssues] change it registers again, and the screens that
/// were above it (a `CorynScreen` inside it, for example) stay above it.
///
/// Init must come first: `Coryn.init`, or `CorynFlutter.init` in `Application.onCreate`.
class CorynScreen extends StatefulWidget {
  const CorynScreen({
    super.key,
    required this.name,
    required this.isDialog,
    this.arguments,
    this.enableTouchRecording = true,
    this.enableUiCapturesRecording = true,
    this.ignoredUxIssues = const <CorynRecordingUxIssue>[],
    required this.child,
  });

  final String name;

  /// Active-screen permissions, ANDed with startRecording and other active screens. Touches need UI captures:
  /// `enableUiCapturesRecording: false` turns touches off too.
  final bool enableTouchRecording;
  final bool enableUiCapturesRecording;

  /// UX issue types not reported while this screen is in front; copied at each registration. They only add to what
  /// the recording ignores (see `CorynScreenRecordingConfiguration.ignoredUxIssues`).
  final Iterable<CorynRecordingUxIssue> ignoredUxIssues;

  /// Whether the screen is a dialog or a bottom sheet shown above another screen.
  final bool isDialog;

  /// Values recorded with the screen, copied at registration. Never pass private data.
  final CorynScreenArguments? arguments;
  final Widget child;

  @override
  State<CorynScreen> createState() => _CorynScreenState();
}

class _CorynScreenState extends State<CorynScreen> {
  late CorynScreenRegistrationImpl _registration;

  /// Replaced registrations, unregistered only once native acknowledged the current one, so a replaced restrictive
  /// screen never leaves native permissive.
  final List<CorynScreenRegistrationImpl> _pending = <CorynScreenRegistrationImpl>[];

  @override
  void initState() {
    super.initState();
    _register();
  }

  @override
  void didUpdateWidget(CorynScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final isSameScreen = oldWidget.name == widget.name && oldWidget.isDialog == widget.isDialog;
    final isChanged =
        !isSameScreen ||
        !_registration.isRegisteredWith(widget.arguments) ||
        oldWidget.enableTouchRecording != widget.enableTouchRecording ||
        oldWidget.enableUiCapturesRecording != widget.enableUiCapturesRecording ||
        // Against the registration's copy: the app may have changed the old collection in place.
        !setEquals(_registration.recordingConfiguration.ignoredUxIssues.toSet(), widget.ignoredUxIssues.toSet());
    if (!isChanged) return;
    final replaced = _registration;
    _pending.add(replaced..supersede());
    // The screens above the replaced one (a nested CorynScreen, for example) go back above the new one.
    _register(above: CorynRuntime.instance.screensAbove(replaced).toSet());
  }

  void _register({Set<CorynScreenRegistrationImpl> above = const <CorynScreenRegistrationImpl>{}}) {
    final registration = CorynScreenRegistrationImpl.register(
      CorynRuntime.instance,
      widget.name,
      widget.isDialog,
      widget.arguments,
      CorynScreenRecordingConfiguration(
        enableTouchRecording: widget.enableTouchRecording,
        enableUiCapturesRecording: widget.enableUiCapturesRecording,
        ignoredUxIssues: widget.ignoredUxIssues,
      ),
      above: above,
    );
    _registration = registration;
    registration.acknowledged.then((_) => _releaseIfAcknowledged());
    _releaseIfAcknowledged();
  }

  void _releaseIfAcknowledged() {
    if (!mounted) return;
    if (!_registration.isAcknowledged) return;
    final released = List<CorynScreenRegistrationImpl>.of(_pending);
    _pending.clear();
    for (final registration in released) {
      registration.unregister();
    }
  }

  @override
  void dispose() {
    _registration.unregister();
    for (final registration in _pending) {
      registration.unregister();
    }
    _pending.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
