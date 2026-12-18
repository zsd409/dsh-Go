enum InkflyFileFilter { all, vault, a, b }

enum InkflyFileNode { a, b, vault }

class InkflyFileItem {
  const InkflyFileItem({
    required this.name,
    required this.size,
    required this.mtime,
    required this.node,
    required this.url,
    this.vaultId,
    this.locked = false,
  });

  final String name, url;
  final int size;
  final num mtime;
  final InkflyFileNode node;
  final String? vaultId;
  final bool locked;

  factory InkflyFileItem.fromVault(Map<String, dynamic> json) {
    final id = json['id'] as String;
    final filename = json['file_name'] as String?;
    return InkflyFileItem(
      name: filename == null || filename.isEmpty ? json['title'] as String : filename,
      size: (json['file_size'] as num?)?.toInt() ?? 0,
      mtime: (json['updated_at'] ?? json['created_at']) as num,
      node: InkflyFileNode.vault,
      vaultId: id,
      locked: json['locked'] == true || json['encryption_mode'] == 'e2ee',
      url: '/#/s/${Uri.encodeComponent(json['share_code'] as String? ?? id)}',
    );
  }

  factory InkflyFileItem.fromJson(Map<String, dynamic> json) => InkflyFileItem(
    name: json['name'] as String,
    size: (json['size'] as num).toInt(),
    mtime: json['mtime'] as num,
    node: switch (json['node']) {
      'a' => InkflyFileNode.a,
      'b' => InkflyFileNode.b,
      _ => throw const FormatException('Unknown file node'),
    },
    url: json['url'] as String,
  );
}

class InkflyFileListing {
  const InkflyFileListing({
    required this.items,
    required this.a,
    required this.b,
    required this.bOnline,
    this.missingSource,
  });
  final String? missingSource;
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
