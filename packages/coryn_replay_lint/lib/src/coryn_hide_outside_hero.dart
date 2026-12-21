import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'coryn_ast_utils.dart';

/// Reports a `Hero` under an enabled `CorynHide` whose `child` has no enabled `CorynHide`,
/// or a `Hero` with a `flightShuttleBuilder` or `placeholderBuilder` that builds no enabled
/// `CorynHide` while its `child` or an ancestor is hidden.
class CorynHideOutsideHero extends MultiAnalysisRule {
  CorynHideOutsideHero()
    : super(
        name: ruleName,
        description:
            'Put CorynHide inside Hero (and its flightShuttleBuilder/placeholderBuilder), not only around Hero.',
      );

  static const String ruleName = 'coryn_hide_outside_hero';

  static const LintCode outsideHeroCode = LintCode(
    ruleName,
    'Put CorynHide inside the Hero, in every route that shows it; the flight is painted in the Overlay, outside the hide around it.',
    correctionMessage: 'Wrap the Hero child in CorynHide in every route that shows it.',
    uniqueName: 'LintCode.coryn_hide_outside_hero',
    severity: DiagnosticSeverity.ERROR,
  );

  static const LintCode shuttleMissingHideCode = LintCode(
    ruleName,
    'Hero flightShuttleBuilder or placeholderBuilder omits CorynHide while the Hero carries hidden content.',
    correctionMessage:
        'Put CorynHide inside the widget returned by flightShuttleBuilder/placeholderBuilder, or keep the default shuttle with CorynHide inside the Hero child.',
    uniqueName: 'LintCode.coryn_hide_outside_hero_shuttle',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  List<DiagnosticCode> get diagnosticCodes => [outsideHeroCode, shuttleMissingHideCode];

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    final index = LibraryAstIndex(context);
    final visitor = _Visitor(this, index);
    registry.addInstanceCreationExpression(this, visitor);
    registry.addMethodInvocation(this, visitor);
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule, this.index);

  final CorynHideOutsideHero rule;
  final LibraryAstIndex index;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) => _check(node);

  @override
  void visitMethodInvocation(MethodInvocation node) => _check(node);

  void _check(AstNode node) {
    final call = asConstructorCall(node);
    if (call == null || call.typeName != 'Hero') return;

    final childExpr = namedArgument(call.argumentList, 'child');
    final childHasHide = index.containsEnabledCorynHide(childExpr);
    final ancestorHasHide = index.hasEnabledCorynHideAncestor(node);

    if (ancestorHasHide && !childHasHide) {
      rule.reportAtNode(node, diagnosticCode: CorynHideOutsideHero.outsideHeroCode);
    }

    if (childHasHide || ancestorHasHide) {
      final shuttleArg = namedArgumentNode(call.argumentList, 'flightShuttleBuilder');
      if (shuttleArg != null && !index.containsEnabledCorynHide(shuttleArg.argumentExpression)) {
        rule.reportAtNode(shuttleArg, diagnosticCode: CorynHideOutsideHero.shuttleMissingHideCode);
      }

      final placeholderArg = namedArgumentNode(call.argumentList, 'placeholderBuilder');
      if (placeholderArg != null && !index.containsEnabledCorynHide(placeholderArg.argumentExpression)) {
        rule.reportAtNode(placeholderArg, diagnosticCode: CorynHideOutsideHero.shuttleMissingHideCode);
      }
    }
  }
}
