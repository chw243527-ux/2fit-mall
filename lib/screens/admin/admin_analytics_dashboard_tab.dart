import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/models.dart';
import '../../services/order_service.dart';
import '../../services/recent_product_service.dart';
import '../../utils/theme.dart';

class AdminAnalyticsDashboardTab extends StatefulWidget {
  const AdminAnalyticsDashboardTab({super.key});

  @override
  State<AdminAnalyticsDashboardTab> createState() =>
      _AdminAnalyticsDashboardTabState();
}

class _AdminAnalyticsDashboardTabState
    extends State<AdminAnalyticsDashboardTab> {
  int _periodDays = 30;
  String _orderType = '전체';
  bool _showComparison = true;
  RecentProductSettings _recentSettings = const RecentProductSettings();
  bool _recentSettingsLoading = true;
  bool _recentSettingsSaving = false;

  @override
  void initState() {
    super.initState();
    _loadRecentSettings();
  }

  Future<void> _loadRecentSettings() async {
    final settings = await RecentProductService.loadSettings();
    if (!mounted) return;
    setState(() {
      _recentSettings = settings;
      _recentSettingsLoading = false;
    });
  }

  Future<void> _saveRecentSettings() async {
    setState(() => _recentSettingsSaving = true);
    final saved = await RecentProductService.saveSettings(_recentSettings);
    if (!mounted) return;
    setState(() => _recentSettingsSaving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(saved ? '최근 본 상품 설정을 저장했습니다.' : '설정 저장에 실패했습니다.'),
        backgroundColor: saved ? AppColors.success : AppColors.error,
      ),
    );
  }

  String _money(double value) {
    final s = value.round().toString();
    final out = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
      out.write(s[i]);
    }
    return '₩$out';
  }

  String _count(num value) => value.round().toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );

  bool _isExcluded(OrderModel order) =>
      order.status == OrderStatus.cancelled ||
      order.status == OrderStatus.refunded;

  bool _isPaid(OrderModel order) {
    if (_isExcluded(order)) return false;
    if (order.paymentStatus != null) {
      final status = order.paymentStatus!.toLowerCase();
      if (status == 'paid' || status == 'done' || status == 'completed') {
        return true;
      }
    }
    return order.status != OrderStatus.pending &&
        order.status != OrderStatus.pendingPayment;
  }

  bool _matchesType(OrderModel order) {
    if (_orderType == '전체') return true;
    final isGroup =
        order.orderType == 'group' || order.orderType == 'additional';
    return _orderType == '단체주문' ? isGroup : !isGroup;
  }

  List<OrderModel> _periodOrders(List<OrderModel> orders) {
    final cutoff = DateTime.now().subtract(Duration(days: _periodDays));
    return orders
        .where((o) => o.createdAt.isAfter(cutoff) && _matchesType(o))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<OrderModel>>(
      stream: OrderService.watchAllOrders(),
      builder: (context, snapshot) {
        final orders = _periodOrders(snapshot.data ?? const []);
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('analytics_daily')
              .orderBy('date', descending: true)
              .limit(120)
              .snapshots(),
          builder: (context, analyticsSnapshot) {
            final ga4 = _readGa4Summary(analyticsSnapshot.data, _periodDays);
            return _buildPage(
              orders,
              ga4,
              loading:
                  snapshot.connectionState == ConnectionState.waiting &&
                  snapshot.data == null,
            );
          },
        );
      },
    );
  }

  _Ga4Summary? _readGa4Summary(
    QuerySnapshot<Map<String, dynamic>>? snapshot,
    int days,
  ) {
    if (snapshot == null || snapshot.docs.isEmpty) return null;
    final cutoff = DateTime.now().subtract(Duration(days: days));
    var visitors = 0;
    var views = 0;
    var carts = 0;
    var checkouts = 0;
    var purchases = 0;
    var revenue = 0.0;
    for (final doc in snapshot.docs) {
      final d = doc.data();
      final date = _dateOf(d['date']) ?? _dateOf(d['day']);
      if (date != null && date.isBefore(cutoff)) continue;
      visitors += _intOf(d['visitors'] ?? d['activeUsers']);
      views += _intOf(d['viewItemCount'] ?? d['view_item']);
      carts += _intOf(d['addToCartCount'] ?? d['add_to_cart']);
      checkouts += _intOf(d['beginCheckoutCount'] ?? d['begin_checkout']);
      purchases += _intOf(d['purchaseCount'] ?? d['purchase']);
      revenue += _doubleOf(d['purchaseRevenue'] ?? d['revenue']);
    }
    return _Ga4Summary(
      visitors: visitors,
      views: views,
      carts: carts,
      checkouts: checkouts,
      purchases: purchases,
      revenue: revenue,
    );
  }

  DateTime? _dateOf(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  int _intOf(Object? value) =>
      value is num ? value.round() : int.tryParse('$value') ?? 0;
  double _doubleOf(Object? value) =>
      value is num ? value.toDouble() : double.tryParse('$value') ?? 0;

  Widget _buildPage(
    List<OrderModel> orders,
    _Ga4Summary? ga4, {
    required bool loading,
  }) {
    final paid = orders.where(_isPaid).toList();
    final revenue = paid.fold<double>(0, (total, o) => total + o.totalAmount);
    final double avg = paid.isEmpty ? 0 : revenue / paid.length;
    final group = paid
        .where((o) => o.orderType == 'group' || o.orderType == 'additional')
        .length;
    final regular = paid.length - group;
    // 현재 화면은 선택 기간의 주문 스트림만 조회하므로 비교기간 금액은
    // 별도 집계 문서가 연결되기 전까지 표시하지 않습니다.
    const double? revenueChange = null;

    return Container(
      color: AppColors.background,
      child: RefreshIndicator(
        onRefresh: () async => setState(() {}),
        child: LayoutBuilder(
          builder: (_, constraints) => ListView(
            padding: EdgeInsets.symmetric(
              horizontal: constraints.maxWidth >= 900 ? 32 : 16,
              vertical: 24,
            ),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1280),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHeader(),
                      const SizedBox(height: 20),
                      _buildFilters(),
                      if (loading) ...[
                        const SizedBox(height: 10),
                        const LinearProgressIndicator(minHeight: 2),
                      ],
                      const SizedBox(height: 20),
                      if (ga4 == null) ...[
                        _notice(
                          'GA4 집계 데이터 대기 중',
                          '주문 매출은 바로 표시되며, 방문자·상품조회·장바구니·결제 퍼널은 analytics_daily 집계 문서가 생성되면 표시됩니다.',
                        ),
                        const SizedBox(height: 16),
                      ],
                      _section(
                        '핵심 지표',
                        LayoutBuilder(
                          builder: (_, c) => GridView.count(
                            crossAxisCount: c.maxWidth >= 1000
                                ? 4
                                : c.maxWidth >= 600
                                ? 2
                                : 1,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                            childAspectRatio: c.maxWidth >= 600 ? 2.55 : 3.5,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            children: [
                              _kpi(
                                '총 매출',
                                _money(revenue),
                                revenueChange == null
                                    ? null
                                    : '${revenueChange >= 0 ? '+' : ''}${revenueChange.toStringAsFixed(1)}%',
                                Icons.payments_rounded,
                                AppColors.primary,
                              ),
                              _kpi(
                                '결제 완료 주문',
                                '${_count(paid.length)}건',
                                null,
                                Icons.receipt_long_rounded,
                                AppColors.info,
                              ),
                              _kpi(
                                '평균 주문 금액',
                                _money(avg),
                                null,
                                Icons.shopping_bag_rounded,
                                AppColors.accent,
                              ),
                              _kpi(
                                '일반 / 단체 주문',
                                '${_count(regular)} / ${_count(group)}건',
                                null,
                                Icons.groups_rounded,
                                AppColors.success,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      _section('매출 추이', _buildRevenueChart(orders)),
                      const SizedBox(height: 16),
                      LayoutBuilder(
                        builder: (_, c) {
                          final funnel = _section(
                            '구매 전환 퍼널',
                            _buildFunnel(ga4, paid.length),
                          );
                          final types = _section(
                            '주문 유형별 성과',
                            _buildOrderTypeCard(regular, group, revenue),
                          );
                          if (c.maxWidth >= 850) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 6, child: funnel),
                                const SizedBox(width: 16),
                                Expanded(flex: 4, child: types),
                              ],
                            );
                          }
                          return Column(
                            children: [
                              funnel,
                              const SizedBox(height: 16),
                              types,
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      _section('상품별 성과', _buildProductTable(paid)),
                      const SizedBox(height: 16),
                      _section(
                        '데이터 점검',
                        _buildDataCheck(ga4, paid.length, revenue),
                      ),
                      const SizedBox(height: 16),
                      _section(
                        '운영 설정',
                        _buildRecentProductSettings(),
                        helper: '고객 홈 화면에 표시되는 최근 본 상품 기준입니다.',
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() => Row(
    children: [
      Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(13),
        ),
        child: const Icon(Icons.insights_rounded, color: Colors.white),
      ),
      const SizedBox(width: 12),
      const Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '분석 대시보드',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
            ),
            SizedBox(height: 4),
            Text(
              '매출은 주문 데이터, 행동 지표는 GA4 집계 데이터를 기준으로 표시합니다.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ],
        ),
      ),
      IconButton.filledTonal(
        tooltip: '새로고침',
        onPressed: () => setState(() {}),
        icon: const Icon(Icons.refresh_rounded),
      ),
    ],
  );

  Widget _buildFilters() => Container(
    padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
    decoration: _box(),
    child: Wrap(
      spacing: 18,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text(
          '조회 기준',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
        ),
        DropdownButtonHideUnderline(
          child: DropdownButton<int>(
            value: _periodDays,
            borderRadius: BorderRadius.circular(12),
            items: const [7, 30, 90, 365]
                .map((d) => DropdownMenuItem(value: d, child: Text('최근 $d일')))
                .toList(),
            onChanged: (v) => setState(() => _periodDays = v ?? 30),
          ),
        ),
        DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: _orderType,
            borderRadius: BorderRadius.circular(12),
            items: const [
              '전체',
              '일반 주문',
              '단체주문',
            ].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) => setState(() => _orderType = v ?? '전체'),
          ),
        ),
        FilterChip(
          label: const Text('이전 기간 비교'),
          selected: _showComparison,
          onSelected: (v) => setState(() => _showComparison = v),
        ),
      ],
    ),
  );

  Widget _buildRecentProductSettings() {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Wrap(
        spacing: 18,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const SizedBox(
            width: 180,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '최근 본 상품 설정',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 4),
                Text(
                  '고객 홈 화면 노출 기준',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
          if (_recentSettingsLoading)
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else ...[
            DropdownButton<int>(
              value: _recentSettings.maxItems,
              underline: const SizedBox.shrink(),
              items: const [5, 10, 15, 20]
                  .map(
                    (value) => DropdownMenuItem(
                      value: value,
                      child: Text('최대 $value개'),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value == null) return;
                setState(
                  () => _recentSettings = RecentProductSettings(
                    maxItems: value,
                    expiryDays: _recentSettings.expiryDays,
                  ),
                );
              },
            ),
            DropdownButton<int>(
              value: _recentSettings.expiryDays,
              underline: const SizedBox.shrink(),
              items: const [0, 7, 14, 30, 60, 90]
                  .map(
                    (value) => DropdownMenuItem(
                      value: value,
                      child: Text(value == 0 ? '만료 없음' : '$value일 후 만료'),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value == null) return;
                setState(
                  () => _recentSettings = RecentProductSettings(
                    maxItems: _recentSettings.maxItems,
                    expiryDays: value,
                  ),
                );
              },
            ),
            FilledButton.icon(
              onPressed: _recentSettingsSaving ? null : _saveRecentSettings,
              icon: _recentSettingsSaving
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined, size: 17),
              label: const Text('저장'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _kpi(
    String title,
    String value,
    String? change,
    IconData icon,
    Color color,
  ) => Container(
    padding: const EdgeInsets.all(16),
    decoration: _box(),
    child: Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: color.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                title,
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (change != null && _showComparison)
                Text(
                  '전 기간 대비 $change',
                  style: TextStyle(
                    fontSize: 10,
                    color: change.startsWith('-')
                        ? AppColors.error
                        : AppColors.success,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _section(String title, Widget child, {String? helper}) => Container(
    padding: const EdgeInsets.all(18),
    decoration: _box(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            if (helper != null) ...[
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  helper,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        child,
      ],
    ),
  );
  BoxDecoration _box() => BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(14),
    boxShadow: [
      BoxShadow(color: Colors.black.withValues(alpha: .04), blurRadius: 8),
    ],
  );
  Widget _notice(String title, String text) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.info.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AppColors.info.withValues(alpha: .2)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline_rounded, color: AppColors.info, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(text, style: const TextStyle(fontSize: 12, height: 1.4)),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _buildRevenueChart(List<OrderModel> orders) {
    final today = DateTime.now();
    final points = List<double>.filled(_periodDays > 30 ? 30 : _periodDays, 0);
    for (final o in orders) {
      if (!_isPaid(o)) continue;
      final diff = today
          .difference(
            DateTime(o.createdAt.year, o.createdAt.month, o.createdAt.day),
          )
          .inDays;
      if (diff >= 0 && diff < points.length) {
        points[points.length - diff - 1] += o.totalAmount;
      }
    }
    final maxY = points.fold<double>(0, (m, v) => v > m ? v : m);
    return SizedBox(
      height: 220,
      child: LineChart(
        LineChartData(
          minY: 0,
          maxY: maxY == 0 ? 1 : maxY * 1.2,
          gridData: const FlGridData(show: false),
          titlesData: const FlTitlesData(show: false),
          borderData: FlBorderData(show: false),
          lineBarsData: [
            LineChartBarData(
              isCurved: true,
              color: AppColors.primary,
              barWidth: 3,
              dotData: const FlDotData(show: false),
              spots: [
                for (var i = 0; i < points.length; i++)
                  FlSpot(i.toDouble(), points[i]),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFunnel(_Ga4Summary? ga4, int paidOrders) {
    final values = ga4 == null
        ? [0, 0, 0, 0, paidOrders]
        : [ga4.visitors, ga4.views, ga4.carts, ga4.checkouts, ga4.purchases];
    final labels = ['방문자', '상품 조회', '장바구니', '결제 시작', '구매 완료'];
    return Column(
      children: [
        for (var i = 0; i < labels.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Row(
              children: [
                SizedBox(
                  width: 72,
                  child: Text(labels[i], style: const TextStyle(fontSize: 11)),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: LinearProgressIndicator(
                      value: values.first == 0
                          ? (i == 4 && paidOrders > 0 ? 1 : 0)
                          : values[i] / values.first,
                      minHeight: 18,
                      backgroundColor: AppColors.surfaceGray,
                      color: i == labels.length - 1
                          ? AppColors.success
                          : AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 55,
                  child: Text(
                    _count(values[i]),
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildOrderTypeCard(int regular, int group, double revenue) => Column(
    children: [
      _metricRow('일반 주문', regular, revenue),
      _metricRow('단체 주문', group, revenue),
    ],
  );
  Widget _metricRow(String label, int count, double total) {
    final ratio = total == 0 ? 0.0 : count / (count + 1);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label),
              Text(
                '${_count(count)}건',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: ratio,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
            color: AppColors.primary,
          ),
        ],
      ),
    );
  }

  Widget _buildProductTable(List<OrderModel> orders) {
    final map = <String, _ProductStat>{};
    for (final o in orders) {
      for (final item in o.items) {
        final row = map.putIfAbsent(
          item.productId,
          () => _ProductStat(item.productName),
        );
        row.views += 0;
        row.quantity += item.quantity;
        row.revenue += item.price * item.quantity;
      }
    }
    final rows = map.values.toList()
      ..sort((a, b) => b.revenue.compareTo(a.revenue));
    if (rows.isEmpty) {
      return const Text(
        '선택한 기간의 상품 매출 데이터가 없습니다.',
        style: TextStyle(color: Colors.grey),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columns: const [
          DataColumn(label: Text('상품')),
          DataColumn(label: Text('판매수량')),
          DataColumn(label: Text('매출')),
        ],
        rows: rows
            .take(20)
            .map(
              (r) => DataRow(
                cells: [
                  DataCell(
                    SizedBox(
                      width: 240,
                      child: Text(r.name, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                  DataCell(Text('${_count(r.quantity)}개')),
                  DataCell(Text(_money(r.revenue))),
                ],
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _buildDataCheck(_Ga4Summary? ga4, int paidOrders, double revenue) {
    if (ga4 == null) {
      return _notice(
        'GA4 대조 대기',
        'Firestore 매출·주문 지표는 표시 중입니다. GA4 Data API 또는 analytics_daily 집계 작업을 연결하면 구매 이벤트와 자동 대조할 수 있습니다.',
      );
    }
    final countDiff = ga4.purchases - paidOrders;
    final revenueDiff = ga4.revenue - revenue;
    return Wrap(
      spacing: 28,
      runSpacing: 16,
      children: [
        _checkItem('GA4 구매 이벤트', '${_count(ga4.purchases)}건'),
        _checkItem('Firestore 결제 완료', '${_count(paidOrders)}건'),
        _checkItem('건수 차이', '${countDiff > 0 ? '+' : ''}$countDiff건'),
        _checkItem('매출 차이', _money(revenueDiff)),
      ],
    );
  }

  Widget _checkItem(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
      const SizedBox(height: 4),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
    ],
  );
}

class _ProductStat {
  _ProductStat(this.name);
  final String name;
  int quantity = 0;
  int views = 0;
  double revenue = 0;
}

class _Ga4Summary {
  const _Ga4Summary({
    required this.visitors,
    required this.views,
    required this.carts,
    required this.checkouts,
    required this.purchases,
    required this.revenue,
  });
  final int visitors;
  final int views;
  final int carts;
  final int checkouts;
  final int purchases;
  final double revenue;
}
