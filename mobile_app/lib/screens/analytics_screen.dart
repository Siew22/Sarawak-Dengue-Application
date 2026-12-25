import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../widgets/ui_kit.dart';

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  bool _loading = true;
  String? _error;
  AnalyticsSummaryData? _data;

  @override
  void initState() {
    super.initState();
    _load();
    ApiService.instance.dataVersion.addListener(_load);
  }

  @override
  void dispose() {
    ApiService.instance.dataVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ApiService.instance.fetchAnalyticsSummary();
      if (!mounted) return;
      setState(() {
        _data = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Color _riskColor(String level) {
    switch (level) {
      case 'High':
        return const Color(0xFFEF4444);
      case 'Medium':
        return const Color(0xFFF59E0B);
      default:
        return const Color(0xFF10B981);
    }
  }

  String _shortTime(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return 'Live';
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Real-Time Analytics'),
        actions: [
          IconButton(
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh Live Data',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const SkeletonList(count: 4)
            : _error != null
                ? ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: _load, child: const Text('Retry')),
                    ],
                  )
                : _data == null
                    ? const Center(child: Text('No analytics data.'))
                    : ListView(
                        padding: const EdgeInsets.all(14),
                        children: [
                          FadeSlideIn(index: 0, child: _buildLiveHeader()),
                          const SizedBox(height: 14),
                          FadeSlideIn(index: 1, child: _build14DayLiveCard()),
                          const SizedBox(height: 14),
                          FadeSlideIn(index: 2, child: _buildSeasonalComparisonCard()),
                          const SizedBox(height: 14),
                          FadeSlideIn(index: 3, child: _buildYearlyTrendCard()),
                          const SizedBox(height: 14),
                          FadeSlideIn(index: 4, child: _buildDistrictComparisonCard()),
                          const SizedBox(height: 14),
                          FadeSlideIn(index: 5, child: _buildModelsEvalCard()),
                        ],
                      ),
      ),
    );
  }

  Widget _buildLiveHeader() {
    final totals = (_data!.liveTimeseries['live_totals'] as Map<String, dynamic>?) ?? {};
    final ts = _shortTime(_data!.generatedAt);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const StatusPill(label: 'LIVE DB', color: Color(0xFF10B981)),
                const SizedBox(width: 8),
                Text('Updated $ts', style: Theme.of(context).textTheme.bodySmall),
                const Spacer(),
                Text(
                  '${totals['facilities_total'] ?? 0} Clinics',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _kpi('Reports', '${totals['reports_total'] ?? 0}', Colors.teal),
                _kpi('Approved', '${totals['reports_approved'] ?? 0}', const Color(0xFF10B981)),
                _kpi('News', '${totals['news_total'] ?? 0}', const Color(0xFFF59E0B)),
                _kpi('Tasks', '${totals['tasks_total'] ?? 0}', const Color(0xFF3B82F6)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _kpi(String label, String val, Color c) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(val, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c)),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget _build14DayLiveCard() {
    final daily = (_data!.liveTimeseries['daily_14d'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.show_chart_rounded, color: Colors.teal),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Last 14 Days Live Activity (MySQL)',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Real-time daily hazard reports, approved cases & crawled dengue news.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _dot(const Color(0xFF0D9488), 'Reports'),
                const SizedBox(width: 12),
                _dot(const Color(0xFF10B981), 'Approved'),
                const SizedBox(width: 12),
                _dot(const Color(0xFFF59E0B), 'News'),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 165,
              width: double.infinity,
              child: daily.isEmpty
                  ? const Center(child: Text('No data'))
                  : CustomPaint(
                      painter: _DailyBarsPainter(
                        days: daily,
                        textColor: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSeasonalComparisonCard() {
    final months = (_data!.liveTimeseries['monthly_comparison'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final histSrc = _data!.historicalTimeseries['csv_source_file']?.toString() ?? 'CSV dataset';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.timeline_rounded, color: Colors.teal),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Seasonal Baseline vs Live Trend',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Normalized (0–100): $histSrc Sarawak seasonality vs live MySQL reports & news.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _dot(const Color(0xFF14B8A6), 'Historical Baseline'),
                const SizedBox(width: 14),
                _dot(const Color(0xFFF97316), 'Live App Signal'),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 175,
              width: double.infinity,
              child: months.isEmpty
                  ? const Center(child: Text('No historical CSV found'))
                  : CustomPaint(
                      painter: _DualLinePainter(
                        points: months,
                        textColor: Theme.of(context).colorScheme.onSurfaceVariant,
                        gridColor: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.35),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildYearlyTrendCard() {
    final years = (_data!.historicalTimeseries['sarawak_by_year'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final swkRows = _data!.historicalTimeseries['sarawak_rows'] ?? 0;
    final totRows = _data!.historicalTimeseries['total_rows'] ?? 0;
    if (years.isEmpty) return const SizedBox.shrink();
    final maxCases = years.fold<int>(1, (acc, e) => math.max(acc, (e['total_cases'] as num?)?.toInt() ?? 0));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.bar_chart_rounded, color: Colors.teal),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Sarawak Historical Outbreak Cases',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Computed live from CSV ($swkRows Sarawak rows / $totRows total).',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            ...years.map((y) {
              final cases = (y['total_cases'] as num?)?.toInt() ?? 0;
              final cnt = (y['outbreak_count'] as num?)?.toInt() ?? 0;
              final dur = (y['avg_duration'] as num?)?.toDouble() ?? 0.0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('${y['year']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        const SizedBox(width: 8),
                        Text('$cases cases • $cnt outbreaks • avg ${dur}d',
                            style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: cases / maxCases,
                        minHeight: 8,
                        color: const Color(0xFF0F766E),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildDistrictComparisonCard() {
    final dists = _data!.districtsComparison;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.compare_arrows_rounded, color: Colors.teal),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Live District Risk vs ML Baseline',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const Divider(height: 18),
            ...dists.map((d) {
              final diff = d.riskScore - d.mlBaselineScore.round();
              final c = _riskColor(d.riskLevel);
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: c.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.withValues(alpha: 0.25)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(d.district, style: const TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(width: 8),
                        StatusPill(label: '${d.riskLevel.toUpperCase()} ${d.riskScore}', color: c),
                        const Spacer(),
                        Text(
                          diff > 0 ? '+$diff surge' : 'baseline',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: diff > 0 ? const Color(0xFFEF4444) : Colors.grey,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Baseline: ${d.mlBaselineScore.toStringAsFixed(1)} • Live Reports: ${d.activeReports} • RL: ${d.rlPolicyUsed}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: (d.riskScore / 100.0).clamp(0.0, 1.0),
                        color: c,
                        minHeight: 6,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildModelsEvalCard() {
    final ml = _data!.mlEvaluation;
    final qa = _data!.qaEvaluation;
    final mlAcc = ((ml['testing_metrics']?['test_accuracy'] as num?)?.toDouble() ?? 0.0) * 100;
    final mlF1 = ml['testing_metrics']?['test_weighted_f1'] ?? '-';
    final mlRows = ml['data_summary']?['total_clean_rows'] ?? 0;
    final swkRows = ml['data_summary']?['sarawak_rows'] ?? 0;
    final mlAlgo = ml['selected_best_model']?.toString() ?? '-';
    final mlSrc = ml['dataset_source']?.toString() ?? '-';

    final qaAcc = ((qa['test_accuracy'] as num?)?.toDouble() ?? 0.0) * 100;
    final qaF1 = qa['test_weighted_f1'] ?? '-';
    final qaSamples = qa['dataset_integration']?['total_samples'] ?? 0;
    final qaClasses = qa['dataset_integration']?['classes_count'] ?? 0;
    final qaAlgo = qa['algorithm']?.toString() ?? '-';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.analytics_outlined, color: Colors.teal),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Live Model Evaluation (From JSON)',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const Divider(height: 18),
            Text('Risk Predictor', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            const SizedBox(height: 3),
            Text(
              'Source: $mlSrc ($mlRows rows, Sarawak: $swkRows)\n'
              'Model: $mlAlgo\n'
              'Test Accuracy: ${mlAcc.toStringAsFixed(2)}% • Weighted F1: $mlF1',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Text('NLP Intent Classifier', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            const SizedBox(height: 3),
            Text(
              'Model: $qaAlgo\n'
              'Samples: $qaSamples across $qaClasses intents\n'
              'Test Accuracy: ${qaAcc.toStringAsFixed(2)}% • Weighted F1: $qaF1',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Text('Reinforcement Learning', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            const SizedBox(height: 3),
            Text(
              'Episodes: ${_data!.rlSummary.totalEpisodes} • Cumulative Reward: ${_data!.rlSummary.cumulativeReward}\n'
              'Crawler: ${_data!.rlSummary.lastSyncStatus}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _dot(Color c, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 9, height: 9, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

class _DailyBarsPainter extends CustomPainter {
  final List<Map<String, dynamic>> days;
  final Color textColor;

  _DailyBarsPainter({required this.days, required this.textColor});

  @override
  void paint(Canvas canvas, Size size) {
    const bottomPad = 24.0;
    const topPad = 14.0;
    final chartH = size.height - bottomPad - topPad;
    final n = days.length;
    final slotW = size.width / n;
    final barW = math.max(5.0, slotW * 0.48);

    int maxVal = 1;
    for (final d in days) {
      final r = (d['reports_count'] as num?)?.toInt() ?? 0;
      final nw = (d['news_count'] as num?)?.toInt() ?? 0;
      maxVal = math.max(maxVal, math.max(r, nw));
    }

    final gridPaint = Paint()
      ..color = textColor.withValues(alpha: 0.16)
      ..strokeWidth = 1;
    for (int g = 0; g <= 2; g++) {
      final y = topPad + chartH * (g / 2);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final repPaint = Paint()..color = const Color(0xFF0D9488);
    final appPaint = Paint()..color = const Color(0xFF10B981);
    final newsLine = Path();

    for (int i = 0; i < n; i++) {
      final d = days[i];
      final rep = (d['reports_count'] as num?)?.toInt() ?? 0;
      final app = (d['approved_count'] as num?)?.toInt() ?? 0;
      final nw = (d['news_count'] as num?)?.toInt() ?? 0;
      final cx = slotW * i + slotW / 2;

      if (rep > 0) {
        final h = (rep / maxVal) * chartH;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - barW / 2, topPad + chartH - h, barW, h),
            const Radius.circular(4),
          ),
          repPaint,
        );
      }
      if (app > 0) {
        final h = (app / maxVal) * chartH;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - barW / 4, topPad + chartH - h, barW / 2, h),
            const Radius.circular(3),
          ),
          appPaint,
        );
      }

      final ny = topPad + chartH - (nw / maxVal) * chartH;
      if (i == 0) {
        newsLine.moveTo(cx, ny);
      } else {
        newsLine.lineTo(cx, ny);
      }

      if (i % 3 == 0 || i == n - 1) {
        final tp = TextPainter(
          text: TextSpan(
            text: d['label']?.toString() ?? '',
            style: TextStyle(fontSize: 9, color: textColor),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(cx - tp.width / 2, size.height - 16));
      }
    }

    canvas.drawPath(
      newsLine,
      Paint()
        ..color = const Color(0xFFF59E0B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
    for (int i = 0; i < n; i++) {
      final nw = (days[i]['news_count'] as num?)?.toInt() ?? 0;
      if (nw > 0) {
        final cx = slotW * i + slotW / 2;
        final ny = topPad + chartH - (nw / maxVal) * chartH;
        canvas.drawCircle(Offset(cx, ny), 3.5, Paint()..color = const Color(0xFFF59E0B));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DailyBarsPainter oldDelegate) => true;
}

class _DualLinePainter extends CustomPainter {
  final List<Map<String, dynamic>> points;
  final Color textColor;
  final Color gridColor;

  _DualLinePainter({required this.points, required this.textColor, required this.gridColor});

  @override
  void paint(Canvas canvas, Size size) {
    const bottomPad = 24.0;
    const topPad = 14.0;
    final chartH = size.height - bottomPad - topPad;
    final n = points.length;
    if (n < 2) return;
    final stepX = size.width / (n - 1);

    final gridPaint = Paint()..color = gridColor..strokeWidth = 1;
    for (int g = 0; g <= 2; g++) {
      final y = topPad + chartH * (g / 2);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final basePath = Path();
    final livePath = Path();
    for (int i = 0; i < n; i++) {
      final b = ((points[i]['baseline_index'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 100.0);
      final l = ((points[i]['live_index'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 100.0);
      final x = stepX * i;
      final by = topPad + chartH - (b / 100.0) * chartH;
      final ly = topPad + chartH - (l / 100.0) * chartH;

      if (i == 0) {
        basePath.moveTo(x, by);
        livePath.moveTo(x, ly);
      } else {
        basePath.lineTo(x, by);
        livePath.lineTo(x, ly);
      }

      if (i % 2 == 0 || i == n - 1) {
        final tp = TextPainter(
          text: TextSpan(text: points[i]['label']?.toString() ?? '', style: TextStyle(fontSize: 9, color: textColor)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset((x - tp.width / 2).clamp(0.0, size.width - tp.width), size.height - 16));
      }
    }

    canvas.drawPath(basePath, Paint()..color = const Color(0xFF14B8A6)..style = PaintingStyle.stroke..strokeWidth = 2.4);
    canvas.drawPath(livePath, Paint()..color = const Color(0xFFF97316)..style = PaintingStyle.stroke..strokeWidth = 2.6);

    for (int i = 0; i < n; i++) {
      final x = stepX * i;
      final l = ((points[i]['live_index'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 100.0);
      if (l > 0) {
        final ly = topPad + chartH - (l / 100.0) * chartH;
        canvas.drawCircle(Offset(x, ly), 3.5, Paint()..color = const Color(0xFFF97316));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DualLinePainter oldDelegate) => true;
}