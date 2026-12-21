import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';

import 'src/coryn_hide_around_copy_source.dart';
import 'src/coryn_hide_image_of_widget.dart';
import 'src/coryn_hide_in_animated_switch.dart';
import 'src/coryn_hide_in_removed_list_item.dart';
import 'src/coryn_hide_outside_hero.dart';
import 'src/coryn_hide_painted_directly.dart';

/// Top-level plugin instance discovered by the Dart Analysis Server.
final plugin = CorynReplayLintPlugin();

/// Analyzer plugin for Coryn Session Replay Flutter SDK privacy rules.
class CorynReplayLintPlugin extends Plugin {
  @override
  String get name => 'coryn_replay_lint';

  @override
  void register(PluginRegistry registry) {
    registry
      ..registerWarningRule(CorynHideOutsideHero())
      ..registerWarningRule(CorynHideInRemovedListItem())
      ..registerWarningRule(CorynHideInAnimatedSwitch())
      ..registerWarningRule(CorynHideAroundCopySource())
      ..registerWarningRule(CorynHideImageOfWidget())
      ..registerWarningRule(CorynHidePaintedDirectly());
  }
}
