import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';

import 'src/retrec_hide_around_copy_source.dart';
import 'src/retrec_hide_image_of_widget.dart';
import 'src/retrec_hide_in_animated_switch.dart';
import 'src/retrec_hide_in_removed_list_item.dart';
import 'src/retrec_hide_outside_hero.dart';
import 'src/retrec_hide_painted_directly.dart';

/// Top-level plugin instance discovered by the Dart Analysis Server.
final plugin = RetrecReplayLintPlugin();

/// Analyzer plugin for Retrec Session Replay Flutter SDK privacy rules.
class RetrecReplayLintPlugin extends Plugin {
  @override
  String get name => 'retrec_replay_lint';

  @override
  void register(PluginRegistry registry) {
    registry
      ..registerWarningRule(RetrecHideOutsideHero())
      ..registerWarningRule(RetrecHideInRemovedListItem())
      ..registerWarningRule(RetrecHideInAnimatedSwitch())
      ..registerWarningRule(RetrecHideAroundCopySource())
      ..registerWarningRule(RetrecHideImageOfWidget())
      ..registerWarningRule(RetrecHidePaintedDirectly());
  }
}
