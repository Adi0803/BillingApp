import '../data/models.dart';

String _squash(String s) => s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// Finds products for the add-item pop-up. Codes rank first (exact code,
/// then codes starting with the text, then codes containing it), then
/// names containing every typed word. "pvc 180" and "180mm" both find
/// "180 MM PVC Casing Pipe".
List<Product> searchProducts(List<Product> products, String query) {
  final q = query.trim();
  if (q.isEmpty) return products;
  final squashedQuery = _squash(q);
  final words = q
      .toUpperCase()
      .split(RegExp(r'\s+'))
      .map(_squash)
      .where((w) => w.isNotEmpty)
      .toList();

  final scored = <(int, Product)>[];
  for (final product in products) {
    final code = product.code.toUpperCase();
    final name = _squash(product.name);
    int? score;
    if (squashedQuery.isNotEmpty && code == squashedQuery) {
      score = 0;
    } else if (squashedQuery.isNotEmpty && code.startsWith(squashedQuery)) {
      score = 1;
    } else if (squashedQuery.isNotEmpty && code.contains(squashedQuery)) {
      score = 2;
    } else if (words.isNotEmpty &&
        words.every((w) => name.contains(w) || code.contains(w))) {
      score = 3;
    }
    if (score != null) scored.add((score, product));
  }
  scored.sort((a, b) {
    final byScore = a.$1.compareTo(b.$1);
    return byScore != 0 ? byScore : a.$2.code.compareTo(b.$2.code);
  });
  return [for (final entry in scored) entry.$2];
}
