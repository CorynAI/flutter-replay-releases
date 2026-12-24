import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'retrec_ast_utils.dart';

/// Reports an enabled `RetrecHide` inside `AnimatedSwitcher`, `AnimatedCrossFade`,
/// `PageTransitionSwitcher`, or `Visibility`/`Offstage` with a non-constant flag,
/// when no outer enabled `RetrecHide` wraps the outermost animated widget.
///
/// Reports `ERROR` when `AnimatedSwitcher.child` holds a `RetrecHide` whose `hide`
/// expression and the switched child's `key` read the same variable (public-to-private race).
/// Reports `WARNING` for other unguarded animated-visibility placements.
class RetrecHideInAnimatedSwitch extends MultiAnalysisRule {
  RetrecHideInAnimatedSwitch()
    : super(
        name: ruleName,
        description: 'Hide a visibility-stable parent outside AnimatedSwitcher, AnimatedCrossFade, PageTransitionSwitcher, Visibility or Offstage.',
      );

  static const String ruleName = 'retrec_hide_in_animated_switch';

  static const LintCode warningCode = LintCode(
    ruleName,
    'Hide a parent that stays mounted, visible and in place for the whole animation.',
    correctionMessage: 'Move RetrecHide outside the AnimatedSwitcher, AnimatedCrossFade, PageTransitionSwitcher, Visibility or Offstage widget.',
    uniqueName: 'LintCode.retrec_hide_in_animated_switch',
    severity: DiagnosticSeverity.WARNING,
  );

  static const LintCode keyRaceErrorCode = LintCode(
    ruleName,
    'AnimatedSwitcher does not rebuild its outgoing child; changing hide in the same build as the key leaves the outgoing child with its old setting. Hide a parent that stays mounted, visible and in place for the whole animation.',
    correctionMessage: 'Wrap AnimatedSwitcher in a visibility-stable RetrecHide, or keep hide fixed per child.',
    uniqueName: 'LintCode.retrec_hide_in_animated_switch_key_race',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  List<DiagnosticCode> get diagnosticCodes => [warningCode, keyRaceErrorCode];

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    final index = LibraryAstIndex(context);
    if (!index.hasEnabledRetrecHide) return;
    final visitor = _Visitor(this, index);
    registry.addInstanceCreationExpression(this, visitor);
    registry.addDotShorthandConstructorInvocation(this, visitor);
    registry.addMethodInvocation(this, visitor);
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule, this.index);

  final RetrecHideInAnimatedSwitch rule;
  final LibraryAstIndex index;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) => _check(node);

  @override
  void visitDotShorthandConstructorInvocation(DotShorthandConstructorInvocation node) => _check(node);

  @override
  void visitMethodInvocation(MethodInvocation node) => _check(node);

  void _check(AstNode node) {
    if (!isEnabledRetrecHide(node)) return;

    final match = _findEnclosingAnimatedWidget(node, depth: 0, visited: <AstNode, int>{});
    if (match == null) return;

    if (match.nearestAnimatedSwitcher != null && _hasSharedKeyAndHideVariable(node, match.switcherChildArg)) {
      rule.reportAtNode(node, diagnosticCode: RetrecHideInAnimatedSwitch.keyRaceErrorCode);
      return;
    }

    rule.reportAtNode(node, diagnosticCode: RetrecHideInAnimatedSwitch.warningCode);
  }

  ({AstNode outermost, AstNode? nearestAnimatedSwitcher, Expression? switcherChildArg})? _findEnclosingAnimatedWidget(
    AstNode node, {
    required int depth,
    required Map<AstNode, int> visited,
  }) {
    if (!markVisited(visited, node, depth)) return null;

    AstNode? outermostAnimated;
    AstNode? nearestAnimatedSwitcher;
    Expression? switcherChildArg;

    AstNode? current = node.parent;
    while (current != null && current is! MethodDeclaration && current is! FunctionDeclaration) {
      if (isEnabledRetrecHide(current)) {
        return null;
      }
      final call = asConstructorCall(current);
      if (call != null && _isAnimatedVisibilityWidget(call, node)) {
        outermostAnimated = current;
        if (nearestAnimatedSwitcher == null && call.typeName == 'AnimatedSwitcher') {
          nearestAnimatedSwitcher = current;
          switcherChildArg = namedArgument(call.argumentList, 'child');
        }
      } else if (current is VariableDeclaration && depth < maxResolutionDepth) {
        for (final ref in index.localVariableReferences(current)) {
          final result = _findEnclosingAnimatedWidget(ref, depth: depth + 1, visited: visited);
          if (result != null) return result;
        }
      }
      current = current.parent;
    }

    if (outermostAnimated != null) {
      if (index.hasEnabledRetrecHideAncestor(outermostAnimated)) return null;
      return (
        outermost: outermostAnimated,
        nearestAnimatedSwitcher: nearestAnimatedSwitcher,
        switcherChildArg: switcherChildArg,
      );
    }

    if (depth >= maxResolutionDepth || current == null) return null;
    for (final site in index.callerSitesForEnclosing(current)) {
      final result = _findEnclosingAnimatedWidget(site, depth: depth + 1, visited: visited);
      if (result != null) return result;
    }
    return null;
  }

  static bool _isAnimatedVisibilityWidget(ConstructorCall call, AstNode descendant) {
    switch (call.typeName) {
      case 'AnimatedSwitcher':
      case 'PageTransitionSwitcher':
        return _isInsideNamedArg(call.argumentList, 'child', descendant);
      case 'AnimatedCrossFade':
        return _isInsideNamedArg(call.argumentList, 'firstChild', descendant) ||
            _isInsideNamedArg(call.argumentList, 'secondChild', descendant);
      case 'Visibility':
        if (!_isInsideNamedArg(call.argumentList, 'child', descendant)) return false;
        final flag = namedArgument(call.argumentList, 'visible');
        return flag != null && evaluateConstantBool(flag) == null;
      case 'Offstage':
        if (!_isInsideNamedArg(call.argumentList, 'child', descendant)) return false;
        final flag = namedArgument(call.argumentList, 'offstage');
        return flag != null && evaluateConstantBool(flag) == null;
      default:
        return false;
    }
  }

  static bool _isInsideNamedArg(ArgumentList args, String name, AstNode descendant) {
    final arg = namedArgumentNode(args, name);
    if (arg == null) return false;
    return descendant.offset >= arg.offset && descendant.end <= arg.end;
  }

  /// Checks whether [hideNode]'s `hide:` expression and the switched child's `key:` expression
  /// share at least one variable/field identifier.
  static bool _hasSharedKeyAndHideVariable(AstNode hideNode, Expression? switcherChild) {
    final hideCall = asConstructorCall(hideNode);
    if (hideCall == null) return false;
    final hideExpr = namedArgument(hideCall.argumentList, 'hide');
    if (hideExpr == null) return false;
    final hideIds = readIdentifierNames(hideExpr);
    if (hideIds.isEmpty) return false;

    final hideKey = namedArgument(hideCall.argumentList, 'key');
    if (hideKey != null && readIdentifierNames(hideKey).intersection(hideIds).isNotEmpty) {
      return true;
    }

    if (switcherChild != null) {
      final childCall = asConstructorCall(switcherChild);
      if (childCall != null) {
        final childKey = namedArgument(childCall.argumentList, 'key');
        if (childKey != null && readIdentifierNames(childKey).intersection(hideIds).isNotEmpty) {
          return true;
        }
      }
    }
    return false;
  }
}
