/// Phase 0 component shape checks shared by the renderer and conformance tests.
library;

class MiniAppComponentIssue {
  const MiniAppComponentIssue({required this.code, required this.field});

  final String code;
  final String field;
}

const Set<String> kMiniAppPhase0Components = <String>{
  'view',
  'row',
  'column',
  'text',
  'image',
  'button',
  'input',
  'list',
  'card',
  'scroll',
  'empty',
  'loading',
};

// Shape checks cover contracts that may be added to the renderer in a later
// phase. The renderer still rejects every non-Phase-0 type after validation.
const Set<String> _knownComponentShapes = <String>{
  ...kMiniAppPhase0Components,
};

MiniAppComponentIssue? validateMiniAppComponent(Object? raw) {
  if (raw is! Map) {
    return const MiniAppComponentIssue(
      code: 'E_PAGE_NODE_INVALID',
      field: 'type',
    );
  }
  final type = raw['type'];
  if (type is! String || !_knownComponentShapes.contains(type)) {
    return const MiniAppComponentIssue(
      code: 'E_PAGE_NODE_INVALID',
      field: 'type',
    );
  }
  switch (type) {
    case 'text':
      if (raw['text'] == null) {
        return const MiniAppComponentIssue(
          code: 'E_PAGE_NODE_INVALID',
          field: 'text',
        );
      }
    case 'image':
      if (raw['src'] == null) {
        return const MiniAppComponentIssue(
          code: 'E_PAGE_NODE_INVALID',
          field: 'src',
        );
      }
    case 'button':
      if (raw['text'] == null && raw['icon'] == null) {
        return const MiniAppComponentIssue(
          code: 'E_PAGE_NODE_INVALID',
          field: 'text',
        );
      }
    case 'list':
      if (raw['items'] == null) {
        return const MiniAppComponentIssue(
          code: 'E_PAGE_NODE_INVALID',
          field: 'items',
        );
      }
      final item = raw['item'];
      if (item is! Map) {
        return const MiniAppComponentIssue(
          code: 'E_PAGE_NODE_INVALID',
          field: 'item',
        );
      }
      if (item['key'] == null) {
        return const MiniAppComponentIssue(
          code: 'E_PAGE_NODE_INVALID',
          field: 'item.key',
        );
      }
  }
  return null;
}
