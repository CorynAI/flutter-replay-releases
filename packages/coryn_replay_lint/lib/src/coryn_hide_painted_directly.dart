import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'coryn_ast_utils.dart';

/// Reports calling `child.paint(context, offset)` directly inside `RenderObject.paint`
/// instead of `context.paintChild(child, offset)`.
///
/// Flutter requires painting children via `PaintingContext.paintChild`; calling `paint`
/// directly puts a `CorynHide` subtree into the parent's picture, causing the SDK to stop
/// UI captures and report `FlutterHidePaintedDirectly`.
class CorynHidePaintedDirectly extends AnalysisRule {
  CorynHidePaintedDirectly()
    : super(
        name: ruleName,
        description: 'Paint RenderObject children with PaintingContext.paintChild, never by calling paint directly.',
      );

  static const String ruleName = 'coryn_hide_painted_directly';

  static const LintCode code = LintCode(
    ruleName,
    'Paint children with PaintingContext.paintChild; the SDK stops UI captures otherwise.',
    correctionMessage: 'Replace direct child.paint(context, offset) with context.paintChild(child, offset).',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    registry.addMethodDeclaration(this, _Visitor(this));
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);
  final CorynHidePaintedDirectly rule;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (node.name.lexeme != 'paint') return;
    final parent = node.parent;
    final enclosing = parent is BlockClassBody ? parent.parent : parent;
    if (enclosing is! ClassDeclaration && enclosing is! MixinDeclaration) return;
    final element = enclosing is ClassDeclaration
        ? enclosing.declaredFragment?.element
        : (enclosing as MixinDeclaration).declaredFragment?.element;
    if (element == null) return;
    if (!isTypeOrSubtypeNamed(element.thisType, 'RenderObject')) return;

    node.body.accept(_DirectPaintBodyVisitor(rule));
  }
}

class _DirectPaintBodyVisitor extends RecursiveAstVisitor<void> {
  _DirectPaintBodyVisitor(this.rule);
  final CorynHidePaintedDirectly rule;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'paint') {
      final target = node.target;
      if (target != null &&
          target is! SuperExpression &&
          target is! ThisExpression &&
          isTypeOrSubtypeNamed(target.staticType, 'RenderObject')) {
        rule.reportAtNode(node);
      }
    }
    super.visitMethodInvocation(node);
  }
}
