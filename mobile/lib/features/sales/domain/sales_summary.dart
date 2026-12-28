// A vendor's own sales figures, from GET /api/listings/mine/sales.

enum SalesPeriod {
  today('today', 'Today'),
  week('7d', '7 Days'),
  month('30d', '30 Days');

  const SalesPeriod(this.query, this.label);

  final String query;
  final String label;
}

int _int(dynamic value) => (value as num?)?.toInt() ?? 0;
double _double(dynamic value) => (value as num?)?.toDouble() ?? 0;

class BestSeller {
  const BestSeller({
    required this.itemName,
    required this.sold,
    required this.sales,
    this.listingId,
  });

  factory BestSeller.fromJson(Map<String, dynamic> json) => BestSeller(
    itemName: json['itemName'] as String? ?? '',
    sold: _int(json['sold']),
    sales: _double(json['sales']),
    listingId: json['listingId'] as String?,
  );

  final String itemName;
  final int sold;
  final double sales;
  // The listing with this name, while one exists; null once it was deleted.
  final String? listingId;
}

class SalesSummary {
  const SalesSummary({
    required this.period,
    this.stallName = '',
    this.itemsSold = 0,
    this.sales = 0,
    this.stockOffered = 0,
    this.soldShare,
    this.orders = 0,
    this.collected = 0,
    this.bestSellers = const [],
    this.ratingAverage,
    this.ratingCount = 0,
  });

  factory SalesSummary.fromJson(
    SalesPeriod period,
    Map<String, dynamic> json,
  ) => SalesSummary(
    period: period,
    stallName: json['stallName'] as String? ?? '',
    itemsSold: _int(json['itemsSold']),
    sales: _double(json['sales']),
    stockOffered: _int(json['stockOffered']),
    soldShare: (json['soldShare'] as num?)?.toInt(),
    orders: _int(json['orders']),
    collected: _int(json['collected']),
    bestSellers: [
      for (final item in json['bestSellers'] as List? ?? const [])
        BestSeller.fromJson(item as Map<String, dynamic>),
    ],
    ratingAverage: (json['ratingAverage'] as num?)?.toDouble(),
    ratingCount: _int(json['ratingCount']),
  );

  final SalesPeriod period;
  // The stall's own rating from customers: only the average and count.
  final double? ratingAverage;
  final int ratingCount;
  final String stallName;
  // Items ordered and not cancelled, collected ones included.
  final int itemsSold;
  final double sales;
  final int stockOffered;
  // Whole percent of the stock offered that sold; null when nothing was offered.
  final int? soldShare;
  // One checkout at the stall counts as one order.
  final int orders;
  final int collected;
  final List<BestSeller> bestSellers;

  bool get hasSales => itemsSold > 0;
}

// Earlier rounds of one item over the last 30 days, for "Previously Sold".
class PreviouslySold {
  const PreviouslySold({
    this.rounds = 0,
    this.averageSold = 0,
    this.averageOffered = 0,
    this.soldShare,
  });

  factory PreviouslySold.fromJson(Map<String, dynamic> json) => PreviouslySold(
    rounds: _int(json['rounds']),
    averageSold: _double(json['averageSold']),
    averageOffered: _double(json['averageOffered']),
    soldShare: (json['soldShare'] as num?)?.toInt(),
  );

  final int rounds;
  final double averageSold;
  final double averageOffered;
  final int? soldShare;
}

// "RM 4.50" under a thousand, then "RM 1.2k", "RM 3M" or "RM 1.5B": the same
// style as compactMoneyLabel on Order Details (one decimal under 100 of the
// unit, none from 100; ".0" dropped), so money reads the same across the
// app.
String salesMoneyLabel(double value) {
  if (value < 1000) return 'RM ${value.toStringAsFixed(2)}';
  const units = [(1e9, 'B'), (1e6, 'M'), (1e3, 'k')];
  var index = units.indexWhere((unit) => value >= unit.$1);
  String digits(int i) {
    final amount = value / units[i].$1;
    var text = amount.toStringAsFixed(amount >= 100 ? 0 : 1);
    if (text.endsWith('.0')) text = text.substring(0, text.length - 2);
    return text;
  }

  // 999,960 rounds to "1000k", so it moves up to "1M".
  while (index > 0 && digits(index) == '1000') {
    index--;
  }
  return 'RM ${digits(index)}${units[index].$2}';
}

// The first name, for short spots such as "Welcome back, …"; details pages
// keep the full name.
String firstNameOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  return parts.first;
}
