import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/models.dart';
import '../services/api_service.dart';

class InfoNewsScreen extends StatefulWidget {
  const InfoNewsScreen({super.key});

  @override
  State<InfoNewsScreen> createState() => _InfoNewsScreenState();
}

class _InfoNewsScreenState extends State<InfoNewsScreen> {
  bool _loading = true;
  String? _error;
  List<NewsItem> _news = [];
  List<DengueResource> _resources = [];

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
      final n = await ApiService.instance.fetchNews();
      final r = await ApiService.instance.fetchDengueResources();
      if (!mounted) return;
      setState(() {
        _news = n;
        _resources = r;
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

  Future<void> _openUrl(String url) async {
    final ok = await launchUrl(Uri.parse(url),
        mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not open $url')));
    }
  }

  Widget _buildNewsCoverBanner(NewsItem n) {
    final isWarn = n.severity == 'warning';
    final isAdv = n.severity == 'advisory';
    final gradColors = isWarn
        ? [const Color(0xFF7F1D1D), const Color(0xFFDC2626)]
        : isAdv
            ? [const Color(0xFF134E4A), const Color(0xFF0F766E)]
            : [const Color(0xFF1E3A8A), const Color(0xFF2563EB)];

    Widget fallbackBanner() {
      return Container(
        height: 120,
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: gradColors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              right: -12,
              bottom: -12,
              child: Icon(
                isWarn
                    ? Icons.warning_amber_rounded
                    : isAdv
                        ? Icons.health_and_safety
                        : Icons.newspaper,
                size: 110,
                color: Colors.white.withValues(alpha: 0.16),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black38,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${n.severity.toUpperCase()} • ${n.district.toUpperCase()}',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        n.publishedDate,
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 11),
                      ),
                    ],
                  ),
                  Text(
                    n.sourceName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.3,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (n.imageUrl != null && n.imageUrl!.startsWith('http')) {
      return SizedBox(
        height: 135,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.network(
              n.imageUrl!,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => fallbackBanner(),
            ),
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.black54, Colors.transparent],
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                ),
              ),
            ),
            Positioned(
              left: 12,
              top: 10,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isWarn ? Colors.red.shade700 : Colors.teal.shade700,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${n.severity.toUpperCase()} • ${n.district}',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return fallbackBanner();
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(20),
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _load, child: const Text('Retry')),
                  ],
                )
              : ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(14),
                  children: [
                    const Text(
                      'Official Sarawak Dengue & iDengue',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    ..._resources.map((r) => Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    Chip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(
                                        r.dataType.toUpperCase(),
                                        style: const TextStyle(fontSize: 10),
                                      ),
                                    ),
                                    Chip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(r.region,
                                          style: const TextStyle(fontSize: 10)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(r.title,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)),
                                const SizedBox(height: 6),
                                Text(r.summaryText),
                                const SizedBox(height: 8),
                                Text(
                                  'Source: ${r.sourceName}\nPeriod: ${r.reportingPeriod}\nVerified: ${r.verifiedDate}',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey.shade600),
                                ),
                                const SizedBox(height: 8),
                                FilledButton.icon(
                                  onPressed: () => _openUrl(r.officialUrl),
                                  icon: const Icon(Icons.open_in_new),
                                  label: const Text('Open iDengue Portal'),
                                ),
                              ],
                            ),
                          ),
                        )),
                    const SizedBox(height: 12),
                    const Text(
                      'Dengue News & Advisories',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    ..._news.map((n) => Card(
                          clipBehavior: Clip.antiAlias,
                          margin: const EdgeInsets.only(bottom: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildNewsCoverBanner(n),
                              Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(n.title,
                                        style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.bold)),
                                    const SizedBox(height: 6),
                                    Text(n.summary,
                                        style: const TextStyle(fontSize: 13)),
                                    const SizedBox(height: 8),
                                    TextButton.icon(
                                      onPressed: () => _openUrl(n.sourceUrl),
                                      icon: const Icon(Icons.open_in_new,
                                          size: 16),
                                      label:
                                          Text('Read Full Article (${n.sourceName})'),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        )),
                  ],
                ),
    );
  }
}