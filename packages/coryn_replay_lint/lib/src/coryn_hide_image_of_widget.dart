import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'coryn_ast_utils.dart';

/// Heuristic warning: `toImage` or `toImageSync` called on `RenderRepaintBoundary`,
/// `OffsetLayer`, or `Scene` in a library that also builds an enabled `CorynHide`.
class CorynHideImageOfWidget extends AnalysisRule {
  CorynHideImageOfWidget()
    : super(
        name: ruleName,
        description:
            'Warn when toImage/toImageSync is called in a library that builds CorynHide; wrap the widget drawing the image in CorynHide.',
      );

  static const String ruleName = 'coryn_hide_image_of_widget';

  static const LintCode code = LintCode(
    ruleName,
    'An image of a widget holds what Flutter painted, hidden or not. Wrap the widget that draws the image in CorynHide.',
    correctionMessage:
        'Wrap the widget that draws this image (e.g. RawImage or CustomPaint) in CorynHide, or suppress if it never captures private content.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    final index = LibraryAstIndex(context);
    if (!index.hasEnabledCorynHide) return;
    registry.addMethodInvocation(this, _Visitor(this));
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);
  final CorynHideImageOfWidget rule;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    if (name != 'toImage' && name != 'toImageSync') return;
    final targetType = node.realTarget?.staticType;
    if (isTypeOrSubtypeNamed(targetType, 'RenderRepaintBoundary') ||
        isTypeOrSubtypeNamed(targetType, 'OffsetLayer') ||
        isTypeOrSubtypeNamed(targetType, 'Scene')) {
      rule.reportAtNode(node);
    }
  }
}
