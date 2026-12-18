enum InkflyFileFilter { all, a, b }

enum InkflyFileNode { a, b }

class InkflyFileItem {
  const InkflyFileItem({
    required this.name,
    required this.size,
    required this.mtime,
    required this.node,
    required this.url,
  });

  final String name, url;
  final int size;
  final num mtime;
  final InkflyFileNode node;

  factory InkflyFileItem.fromJson(Map<String, dynamic> json) => InkflyFileItem(
    name: json['name'] as String,
    size: (json['size'] as num).toInt(),
    mtime: json['mtime'] as num,
    node: InkflyFileNode.values.byName(json['node'] as String),
    url: json['url'] as String,
  );
}

class InkflyFileListing {
  const InkflyFileListing({required this.items, required this.a, required this.b, required this.bOnline});
  final List<InkflyFileItem> items;
  final Object? a, b;
  final bool bOnline;

  factory InkflyFileListing.fromJson(Map<String, dynamic> json) => InkflyFileListing(
    items: List.unmodifiable((json['items'] as List).cast<Map<String, dynamic>>().map(InkflyFileItem.fromJson)),
    a: json['a'],
    b: json['b'],
    bOnline: json['b_online'] as bool,
  );
}

class InkflyFileSpace {
  const InkflyFileSpace({
    required this.total,
    required this.used,
    required this.free,
    required this.a,
    required this.b,
  });
  final int total, used, free;
  final Object? a, b;

  factory InkflyFileSpace.fromJson(Map<String, dynamic> json) => InkflyFileSpace(
    total: (json['total'] as num).toInt(),
    used: (json['used'] as num).toInt(),
    free: (json['free'] as num).toInt(),
    a: json['a'],
    b: json['b'],
  );
}
// ~ Inkfly
