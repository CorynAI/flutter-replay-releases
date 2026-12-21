/// Coryn Session Replay SDK for Flutter (Android; other platforms are no-ops).
library;

export 'src/capture/coryn_capture_stats.dart' show CorynCaptureStats;
export 'src/capture/coryn_hide.dart' show CorynHide, RenderCorynHide;
export 'src/capture/coryn_root.dart' show CorynRoot, RenderCorynRoot;
export 'src/configuration.dart';
export 'src/coryn.dart' show Coryn;
export 'src/network/coryn_api_request.dart';
export 'src/network/coryn_api_request_builder.dart' show CorynApiRequestBuilder;
export 'src/screens/coryn_navigator_observer.dart' show CorynNavigatorObserver;
export 'src/screens/coryn_screen.dart' show CorynScreen;
export 'src/screens/coryn_screen_arguments.dart' show CorynScreenArguments;
export 'src/screens/coryn_screen_registration.dart' show CorynScreenRegistration;
export 'src/state/coryn_state.dart';
export 'src/state/coryn_state_scope.dart' show CorynStateScope, CorynValueListenableStateProvider;
export 'src/ux/coryn_ignore_ux_issues.dart' show CorynIgnoreUxIssues, RenderCorynIgnoreUxIssues;
export 'src/ux/coryn_ux_issue.dart'
    show CorynIgnoreApiError, CorynIgnoreExcessiveApiCalls, CorynRecordingUxIssue, CorynUxIssue;
