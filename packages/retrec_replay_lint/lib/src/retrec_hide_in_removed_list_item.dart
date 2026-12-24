import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';

import 'retrec_ast_utils.dart';

/// Reports `AnimatedList` / `SliverAnimatedList` / `AnimatedGrid` `removeItem` calls whose
/// removed-item builder builds no enabled `RetrecHide` while the list's `itemBuilder` builds one
/// and the list is not wrapped in an enabled `RetrecHide`.
class RetrecHideInRemovedListItem extends AnalysisRule {
  RetrecHideInRemovedListItem()
    : super(
        name: ruleName,
        description:
            'Build RetrecHide in the removed-item builder of AnimatedList, SliverAnimatedList or AnimatedGrid.',
      );

  static const String ruleName = 'retrec_hide_in_removed_list_item';

  static const LintCode code = LintCode(
    ruleName,
    'Build RetrecHide in the removed-item builder too, or hide the whole list.',
    correctionMessage:
        'Wrap the widget returned by the removeItem builder in RetrecHide, or wrap the whole list in RetrecHide.',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  DiagnosticCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    final index = LibraryAstIndex(context);
    if (!index.hasEnabledRetrecHide) return;

    final hiddenLists = _collectHiddenLists(index);
    if (hiddenLists.isEmpty) return;

    registry.addMethodInvocation(this, _Visitor(this, index, hiddenLists));
  }

  static List<_HiddenAnimatedList> _collectHiddenLists(LibraryAstIndex index) {
    final collector = _AnimatedListCollector(index);
    for (final unit in index.units) {
      unit.accept(collector);
    }
    return collector.lists;
  }
}

enum _AnimatedListKind {
  animatedList('AnimatedList', 'AnimatedListState'),
  sliverAnimatedList('SliverAnimatedList', 'SliverAnimatedListState'),
  animatedGrid('AnimatedGrid', 'AnimatedGridState');

  const _AnimatedListKind(this.widgetName, this.stateName);
  final String widgetName;
  final String stateName;

  static _AnimatedListKind? fromWidget(String? name) {
    for (final kind in values) {
      if (kind.widgetName == name) return kind;
    }
    return null;
  }

  static _AnimatedListKind? fromStateType(MethodInvocation node) {
    final targetType = node.realTarget?.staticType;
    for (final kind in values) {
      if (isTypeOrSubtypeNamed(targetType, kind.stateName)) return kind;
    }
    return null;
  }
}

final class _HiddenAnimatedList {
  _HiddenAnimatedList({required this.kind, required this.keyElement});

  final _AnimatedListKind kind;
  final Element? keyElement;
}

class _AnimatedListCollector extends RecursiveAstVisitor<void> {
  _AnimatedListCollector(this.index);

  final LibraryAstIndex index;
  final List<_HiddenAnimatedList> lists = <_HiddenAnimatedList>[];

  void _check(AstNode node) {
    final call = asConstructorCall(node);
    if (call == null) return;
    final kind = _AnimatedListKind.fromWidget(call.typeName);
    if (kind == null) return;
    // If the whole list is wrapped in an enabled RetrecHide, removed items stay hidden.
    if (index.hasEnabledRetrecHideAncestor(node)) return;
    final itemBuilder = namedArgument(call.argumentList, 'itemBuilder');
    if (index.containsEnabledRetrecHide(itemBuilder)) {
      final keyExpr = namedArgument(call.argumentList, 'key');
      lists.add(_HiddenAnimatedList(kind: kind, keyElement: _extractKeyElement(keyExpr)));
    }
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    _check(node);
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitDotShorthandConstructorInvocation(DotShorthandConstructorInvocation node) {
    _check(node);
    super.visitDotShorthandConstructorInvocation(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    _check(node);
    super.visitMethodInvocation(node);
  }

  static Element? _extractKeyElement(Expression? expr) {
    if (expr is SimpleIdentifier) return _normalizeElement(expr.element);
    if (expr is PrefixedIdentifier) return _normalizeElement(expr.identifier.element);
    if (expr is PropertyAccess) return _normalizeElement(expr.propertyName.element);
    return null;
  }

  static Element? _normalizeElement(Element? element) {
    if (element is PropertyAccessorElement) return element.variable;
    return element;
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule, this.index, this.hiddenLists);

  final RetrecHideInRemovedListItem rule;
  final LibraryAstIndex index;
  final List<_HiddenAnimatedList> hiddenLists;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name != 'removeItem') return;

    final args = node.argumentList.arguments;
    final positional = [
      for (final a in args)
        if (a is! NamedArgument) a.argumentExpression,
    ];
    if (positional.length < 2) return;

    final durationExpr = namedArgument(node.argumentList, 'duration');
    if (durationExpr != null && isZeroDuration(durationExpr)) return;

    final kind = _AnimatedListKind.fromStateType(node);
    if (kind == null) return;

    if (!_matchesHiddenList(node, kind)) return;

    final builderExpr = positional[1];
    if (!index.containsEnabledRetrecHide(builderExpr)) {
      rule.reportAtNode(node);
    }
  }

  bool _matchesHiddenList(MethodInvocation node, _AnimatedListKind kind) {
    final keyElement = _extractKeyFromTarget(node.realTarget);
    for (final list in hiddenLists) {
      if (list.kind != kind) continue;
      if (keyElement != null && list.keyElement != null) {
        if (keyElement == list.keyElement) return true;
      } else {
        return true;
      }
    }
    return false;
  }

  static Element? _extractKeyFromTarget(Expression? target) {
    if (target == null) return null;
    if (target is PostfixExpression) return _extractKeyFromTarget(target.operand);
    if (target is PropertyAccess && target.propertyName.name == 'currentState') {
      return _AnimatedListCollector._extractKeyElement(target.target);
    }
    if (target is PrefixedIdentifier && target.identifier.name == 'currentState') {
      return _AnimatedListCollector._normalizeElement(target.prefix.element);
    }
    return null;
  }
}
