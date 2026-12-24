/// Retrec Session Replay SDK for Flutter (Android; other platforms are no-ops).
library;

export 'src/capture/retrec_capture_stats.dart' show RetrecCaptureStats;
export 'src/capture/retrec_hide.dart' show RetrecHide, RenderRetrecHide;
export 'src/capture/retrec_root.dart' show RetrecRoot, RenderRetrecRoot;
export 'src/configuration.dart';
export 'src/network/retrec_api_request.dart';
export 'src/network/retrec_api_request_builder.dart' show RetrecApiRequestBuilder;
export 'src/retrec.dart' show Retrec;
export 'src/screens/retrec_navigator_observer.dart' show RetrecNavigatorObserver;
export 'src/screens/retrec_screen.dart' show RetrecScreen;
export 'src/screens/retrec_screen_arguments.dart' show RetrecScreenArguments;
export 'src/screens/retrec_screen_registration.dart' show RetrecScreenRegistration;
export 'src/state/retrec_state.dart';
export 'src/state/retrec_state_scope.dart' show RetrecStateScope, RetrecValueListenableStateProvider;
export 'src/ux/retrec_ignore_ux_issues.dart' show RetrecIgnoreUxIssues, RenderRetrecIgnoreUxIssues;
export 'src/ux/retrec_ux_issue.dart'
    show RetrecIgnoreApiError, RetrecIgnoreExcessiveApiCalls, RetrecRecordingUxIssue, RetrecUxIssue;
