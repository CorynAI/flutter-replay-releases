import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'retrec_ast_utils.dart';

/// Reports a `Hero` under an enabled `RetrecHide` whose `child` has no enabled `RetrecHide`,
/// or a `Hero` with a `flightShuttleBuilder` or `placeholderBuilder` that builds no enabled
/// `RetrecHide` while its `child` or an ancestor is hidden.
class RetrecHideOutsideHero extends MultiAnalysisRule {
  RetrecHideOutsideHero()
    : super(
        name: ruleName,
        description:
            'Put RetrecHide inside Hero (and its flightShuttleBuilder/placeholderBuilder), not only around Hero.',
      );

  static const String ruleName = 'retrec_hide_outside_hero';

  static const LintCode outsideHeroCode = LintCode(
    ruleName,
    'Put RetrecHide inside the Hero, in every route that shows it; the flight is painted in the Overlay, outside the hide around it.',
    correctionMessage: 'Wrap the Hero child in RetrecHide in every route that shows it.',
    uniqueName: 'LintCode.retrec_hide_outside_hero',
    severity: DiagnosticSeverity.ERROR,
  );

  static const LintCode shuttleMissingHideCode = LintCode(
    ruleName,
    'Hero flightShuttleBuilder or placeholderBuilder omits RetrecHide while the Hero carries hidden content.',
    correctionMessage: 'Put RetrecHide inside the widget returned by flightShuttleBuilder/placeholderBuilder, or keep the default shuttle with RetrecHide inside the Hero child.',
    uniqueName: 'LintCode.retrec_hide_outside_hero_shuttle',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  List<DiagnosticCode> get diagnosticCodes => [outsideHeroCode, shuttleMissingHideCode];

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    final index = LibraryAstIndex(context);
    final visitor = _Visitor(this, index);
    registry.addInstanceCreationExpression(this, visitor);
    registry.addDotShorthandConstructorInvocation(this, visitor);
    registry.addMethodInvocation(this, visitor);
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule, this.index);

  final RetrecHideOutsideHero rule;
  final LibraryAstIndex index;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) => _check(node);

  @override
  void visitDotShorthandConstructorInvocation(DotShorthandConstructorInvocation node) => _check(node);

  @override
  void visitMethodInvocation(MethodInvocation node) => _check(node);

  void _check(AstNode node) {
    final call = asConstructorCall(node);
    if (call == null || call.typeName != 'Hero') return;

    final childExpr = namedArgument(call.argumentList, 'child');
    final childHasHide = index.containsEnabledRetrecHide(childExpr);
    final ancestorHasHide = index.hasEnabledRetrecHideAncestor(node);

    if (ancestorHasHide && !childHasHide) {
      rule.reportAtNode(node, diagnosticCode: RetrecHideOutsideHero.outsideHeroCode);
    }

    if (childHasHide || ancestorHasHide) {
      final shuttleArg = namedArgumentNode(call.argumentList, 'flightShuttleBuilder');
      if (shuttleArg != null && !index.containsEnabledRetrecHide(shuttleArg.argumentExpression)) {
        rule.reportAtNode(shuttleArg, diagnosticCode: RetrecHideOutsideHero.shuttleMissingHideCode);
      }

      final placeholderArg = namedArgumentNode(call.argumentList, 'placeholderBuilder');
      if (placeholderArg != null && !index.containsEnabledRetrecHide(placeholderArg.argumentExpression)) {
        rule.reportAtNode(placeholderArg, diagnosticCode: RetrecHideOutsideHero.shuttleMissingHideCode);
      }
    }
  }
}
