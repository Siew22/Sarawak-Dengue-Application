import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/theme_controller.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../widgets/ui_kit.dart';

// Crisp cool-slate dark map filter (avoids muddy brown oceans)
Widget _darkMapTileBuilder(
  BuildContext context,
  Widget tileWidget,
  TileImage tile,
) {
  return ColorFiltered(
    colorFilter: const ColorFilter.matrix(<double>[
      -0.23, -0.45, -0.12, 0, 224,
      -0.23, -0.45, -0.12, 0, 232,
      -0.23, -0.45, -0.12, 0, 244,
      0,     0,     0,     1, 0,
    ]),
    child: tileWidget,
  );
}

class MapScreen extends StatefulWidget {
  final void Function(String district)? onViewDistrictReports;

  const MapScreen({super.key, this.onViewDistrictReports});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  static const Map<String, String> _shortCodes = {
    'Kuching': 'KCH', 'Samarahan': 'SMR', 'Serian': 'SRN', 'Sri Aman': 'SRA',
    'Betong': 'BTG', 'Sarikei': 'SRK', 'Sibu': 'SIB', 'Mukah': 'MUK',
    'Kapit': 'KPT', 'Bintulu': 'BTU', 'Miri': 'MIR', 'Limbang': 'LMB',
  };

  final MapController _mapController = MapController();
  bool _loading = true;
  String? _error;
  List<DistrictRisk> _districts = [];
  List<AnonymizedPin> _pins = [];
  List<HazardReport> _fullReports = [];
  List<FacilityItem> _facilities = [];
  FacilityItem? _selectedFacility;
  bool _showFacilities = false;
  bool _useEsriMap = true;
  double _currentZoom = 6.5;
  String? _tileErrorMsg;
  LatLng? _myLocation;
  bool _locatingMe = false;

  @override
  void initState() {
    super.initState();
    _loadMapData();
    ApiService.instance.dataVersion.addListener(_silentRefresh);
  }

  @override
  void dispose() {
    ApiService.instance.dataVersion.removeListener(_silentRefresh);
    super.dispose();
  }

  Future<void> _silentRefresh() async {
    try {
      final summary = await ApiService.instance.fetchMapRiskSummary();
      final reports = await ApiService.instance.fetchPublicReports();
      final facs = await ApiService.instance.fetchFacilities();
      if (!mounted) return;
      setState(() {
        _districts = summary.districts;
        _pins = summary.pins;
        _fullReports = reports;
        _facilities = facs;
        _loading = false;
        _error = null;
      });
    } catch (_) {}
  }

  Future<void> _loadMapData() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final summary = await ApiService.instance.fetchMapRiskSummary();
      final reports = await ApiService.instance.fetchPublicReports();
      final facs = await ApiService.instance.fetchFacilities();
      if (!mounted) return;
      setState(() {
        _districts = summary.districts;
        _pins = summary.pins;
        _fullReports = reports;
        _facilities = facs;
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

  Color _clinicColor(FacilityItem f) {
    final t = f.facilityType.toUpperCase();
    if (t.contains('HOSPITAL')) return const Color(0xFFE11D48);
    if (t.contains('DESA')) return const Color(0xFF0D9488);
    return const Color(0xFF2563EB);
  }

  IconData _clinicIcon(FacilityItem f) {
    final t = f.facilityType.toUpperCase();
    if (t.contains('HOSPITAL')) return Icons.local_hospital_rounded;
    if (t.contains('DESA')) return Icons.healing_rounded;
    return Icons.medical_services_rounded;
  }

  String _riskAdvice(String level) {
    switch (level) {
      case 'High':
        return 'High Risk: Active hazards or high seasonal baseline detected. Clear stagnant water daily and use repellent at dawn/dusk.';
      case 'Medium':
        return 'Moderate Risk: Conduct weekly Cari & Musnah checks around drains, containers, and gutters.';
      default:
        return 'Low Risk: Keep up routine weekly checks and report any stagnant water hazards.';
    }
  }

  void _zoomBy(double delta) {
    final nextZoom = (_currentZoom + delta).clamp(5.0, 17.0);
    setState(() => _currentZoom = nextZoom);
    _mapController.move(_mapController.camera.center, nextZoom);
  }

  void _focusOn(LatLng target, double zoom) {
    setState(() => _currentZoom = zoom);
    _mapController.move(target, zoom);
  }

  String _nearestDistrictName(double lat, double lon) {
    if (_districts.isEmpty) return 'Sarawak';
    DistrictRisk best = _districts.first;
    double bestDist = double.infinity;
    for (final d in _districts) {
      final dl = lat - d.centerLat;
      final dn = lon - d.centerLon;
      final dist = dl * dl + dn * dn;
      if (dist < bestDist) {
        bestDist = dist;
        best = d;
      }
    }
    return best.district;
  }

  Future<void> _goToMyLocation() async {
    if (_locatingMe) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _locatingMe = true);
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Please turn on GPS / Location Services on your phone.'),
          ),
        );
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Location permission denied.')),
        );
        return;
      }
      if (perm == LocationPermission.deniedForever) {
        messenger.showSnackBar(
          SnackBar(
            content: const Text('Location permission permanently denied.'),
            action: SnackBarAction(
              label: 'Settings',
              onPressed: () => Geolocator.openAppSettings(),
            ),
          ),
        );
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      ).timeout(const Duration(seconds: 12));

      if (!mounted) return;
      final me = LatLng(pos.latitude, pos.longitude);
      final near = _nearestDistrictName(pos.latitude, pos.longitude);
      setState(() {
        _myLocation = me;
        _selectedFacility = null;
      });
      _focusOn(me, 13.5);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Located: $near (${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)})',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Could not get GPS location: ${e.toString().replaceFirst("Exception: ", "")}',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _locatingMe = false);
    }
  }

  void _selectClinic(FacilityItem f) {
    setState(() {
      _showFacilities = true;
      _selectedFacility = f;
    });
    final targetZoom = _currentZoom < 12.0 ? 12.5 : _currentZoom;
    _focusOn(LatLng(f.latitude, f.longitude), targetZoom);
  }

  Future<void> _openUrl(String url) async {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  Future<void> _callPhone(String phone) async {
    final cleaned = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleaned.isEmpty) return;
    await launchUrl(Uri(scheme: 'tel', path: cleaned));
  }

  void _openClinicSearch() {
    String query = '';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheet) {
          final filtered = _facilities.where((f) {
            if (query.trim().isEmpty) return true;
            final q = query.toLowerCase();
            return f.facilityName.toLowerCase().contains(q) ||
                f.district.toLowerCase().contains(q) ||
                f.facilityType.toLowerCase().contains(q);
          }).toList();

          return SizedBox(
            height: MediaQuery.of(context).size.height * 0.72,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Find Clinic / Hospital (${filtered.length})',
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Search name, district (e.g. Kuching, Sibu)...',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                    onChanged: (v) => setSheet(() => query = v),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(child: Text('No matching clinics found.'))
                        : ListView.builder(
                            itemCount: filtered.length.clamp(0, 60),
                            itemBuilder: (_, i) {
                              final f = filtered[i];
                              final c = _clinicColor(f);
                              return ListTile(
                                contentPadding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                leading: Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: c.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(_clinicIcon(f), color: c, size: 20),
                                ),
                                title: Text(f.facilityName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14)),
                                subtitle: Text(
                                    '${f.facilityType} • ${f.district}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12)),
                                trailing:
                                    const Icon(Icons.chevron_right_rounded),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _selectClinic(f);
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildClinicInfoBar(FacilityItem f) {
    final c = _clinicColor(f);
    final hasPhone = f.phone != null && f.phone!.trim().isNotEmpty;
    final hasAddr = f.address != null && f.address!.trim().isNotEmpty;
    final locText = hasAddr
        ? '${f.address!.trim()}, ${f.district}'
        : '${f.district}, Sarawak (${f.latitude.toStringAsFixed(4)}, ${f.longitude.toStringAsFixed(4)})';

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: c.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(_clinicIcon(f), color: c, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      f.facilityName,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    StatusPill(label: f.facilityType, color: c),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, size: 20),
                onPressed: () => setState(() => _selectedFacility = null),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.location_on_outlined,
                  size: 16, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  locText,
                  style: const TextStyle(fontSize: 12),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.phone_outlined,
                  size: 16, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  hasPhone ? f.phone!.trim() : 'Phone not listed in MOH dataset',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: hasPhone ? FontWeight.w600 : FontWeight.normal,
                    color: hasPhone
                        ? null
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _openUrl(
                    'https://www.google.com/maps/search/?api=1&query=${f.latitude},${f.longitude}',
                  ),
                  icon: const Icon(Icons.directions_rounded, size: 18),
                  label: const Text('Directions'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: hasPhone
                    ? OutlinedButton.icon(
                        onPressed: () => _callPhone(f.phone!),
                        icon: const Icon(Icons.call_rounded, size: 18),
                        label: const Text('Call'),
                      )
                    : OutlinedButton.icon(
                        onPressed: () => _openUrl(
                          'https://www.google.com/search?q=${Uri.encodeComponent('${f.facilityName} ${f.district} Sarawak phone')}',
                        ),
                        icon: const Icon(Icons.search_rounded, size: 18),
                        label: const Text('Find Phone'),
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = ThemeController.instance.isDark;
    final tileUrl = _useEsriMap
        ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}'
        : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
    final useShortNames = _currentZoom < 8.0;
    final zoomedInForClinics = _currentZoom >= 8.5;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Zones (${_districts.length}) • Pins (${_pins.length})',
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Search Clinics',
                onPressed: _facilities.isEmpty ? null : _openClinicSearch,
                icon: const Icon(Icons.search_rounded, size: 20),
              ),
              ActionChip(
                visualDensity: VisualDensity.compact,
                label: Text(_useEsriMap ? 'Esri' : 'OSM',
                    style: const TextStyle(fontSize: 11)),
                onPressed: () => setState(() {
                  _useEsriMap = !_useEsriMap;
                  _tileErrorMsg = null;
                }),
              ),
              const SizedBox(width: 6),
              FilterChip(
                visualDensity: VisualDensity.compact,
                label: Text('Clinics (${_facilities.length})',
                    style: const TextStyle(fontSize: 11)),
                selected: _showFacilities,
                onSelected: (v) => setState(() {
                  _showFacilities = v;
                  if (!v) _selectedFacility = null;
                }),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: _loadMapData,
                icon: const Icon(Icons.refresh_rounded, size: 20),
                tooltip: 'Refresh Map',
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            FilledButton(
                                onPressed: _loadMapData,
                                child: const Text('Retry')),
                          ],
                        ),
                      ),
                    )
                  : Stack(
                      children: [
                        FlutterMap(
                          mapController: _mapController,
                          options: MapOptions(
                            initialCenter: const LatLng(2.6, 112.4),
                            initialZoom: _currentZoom,
                            backgroundColor: isDark
                                ? const Color(0xFF101918)
                                : const Color(0xFFE8EEF2),
                            onTap: (_, __) {
                              if (_selectedFacility != null) {
                                setState(() => _selectedFacility = null);
                              }
                            },
                            onPositionChanged: (pos, _) {
                              if ((pos.zoom - _currentZoom).abs() > 0.25) {
                                setState(() => _currentZoom = pos.zoom);
                              } else {
                                _currentZoom = pos.zoom;
                              }
                            },
                          ),
                          children: [
                            TileLayer(
                              key: ValueKey('$tileUrl-$isDark'),
                              urlTemplate: tileUrl,
                              userAgentPackageName:
                                  'my.sarawak.dengue.sarawak_dengue_app',
                              tileProvider: NetworkTileProvider(
                                headers: {
                                  'User-Agent':
                                      'SarawakDengueGuard/3.0 (academic-sarawak-prototype)',
                                },
                              ),
                              tileBuilder: isDark ? _darkMapTileBuilder : null,
                              errorTileCallback: (tile, err, _) {
                                if (mounted && _tileErrorMsg == null) {
                                  WidgetsBinding.instance
                                      .addPostFrameCallback((_) {
                                    if (mounted) {
                                      setState(
                                          () => _tileErrorMsg = err.toString());
                                    }
                                  });
                                }
                              },
                            ),
                            CircleLayer(
                              circles: _districts.map((d) {
                                final c = _riskColor(d.riskLevel);
                                return CircleMarker(
                                  point: LatLng(d.centerLat, d.centerLon),
                                  radius: useShortNames ? 20 : 28,
                                  color: c.withValues(alpha: 0.2),
                                  borderColor: c,
                                  borderStrokeWidth: 2,
                                );
                              }).toList(),
                            ),
                            MarkerLayer(
                              markers: [
                                if (_showFacilities)
                                  ..._facilities.map((f) {
                                    final isSelected =
                                        _selectedFacility?.id == f.id;
                                    final c = _clinicColor(f);
                                    // Clean tiny dots when zoomed out so risk badges stay readable
                                    if (!zoomedInForClinics && !isSelected) {
                                      return Marker(
                                        point: LatLng(f.latitude, f.longitude),
                                        width: 10,
                                        height: 10,
                                        child: GestureDetector(
                                          onTap: () => _selectClinic(f),
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: c.withValues(alpha: 0.85),
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                  color: Colors.white,
                                                  width: 1.2),
                                            ),
                                          ),
                                        ),
                                      );
                                    }
                                    return Marker(
                                      point: LatLng(f.latitude, f.longitude),
                                      width: isSelected ? 40 : 28,
                                      height: isSelected ? 40 : 28,
                                      child: GestureDetector(
                                        onTap: () => _selectClinic(f),
                                        child: AnimatedContainer(
                                          duration:
                                              const Duration(milliseconds: 160),
                                          decoration: BoxDecoration(
                                            color: isSelected ? c : Colors.white,
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: isSelected ? Colors.white : c,
                                              width: isSelected ? 3 : 2,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: (isSelected
                                                        ? c
                                                        : Colors.black)
                                                    .withValues(alpha: 0.35),
                                                blurRadius: isSelected ? 10 : 4,
                                              ),
                                            ],
                                          ),
                                          child: Icon(
                                            _clinicIcon(f),
                                            color: isSelected ? Colors.white : c,
                                            size: isSelected ? 20 : 15,
                                          ),
                                        ),
                                      ),
                                    );
                                  }),
                                ..._districts.map((d) {
                                  final c = _riskColor(d.riskLevel);
                                  final label = useShortNames
                                      ? '${_shortCodes[d.district] ?? d.district} ${d.riskScore}'
                                      : '${d.district} ${d.riskScore}';
                                  return Marker(
                                    point: LatLng(d.centerLat, d.centerLon),
                                    width: useShortNames ? 72 : 114,
                                    height: 36,
                                    child: GestureDetector(
                                      onTap: () => _showDistrictSheet(d),
                                      child: Center(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 7, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: c,
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            boxShadow: const [
                                              BoxShadow(
                                                  color: Colors.black38,
                                                  blurRadius: 4)
                                            ],
                                          ),
                                          child: Text(
                                            label,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                                ..._pins.map((p) {
                                  return Marker(
                                    point: LatLng(
                                        p.publicLatitude, p.publicLongitude),
                                    width: 34,
                                    height: 34,
                                    child: GestureDetector(
                                      onTap: () => _showPinSheet(p),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: Colors.deepPurple.shade700,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                              color: Colors.white, width: 2),
                                        ),
                                        child: const Icon(
                                          Icons.warning_amber_rounded,
                                          color: Colors.white,
                                          size: 18,
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                                // You Are Here GPS dot
                                if (_myLocation != null)
                                  Marker(
                                    point: _myLocation!,
                                    width: 38,
                                    height: 38,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF2563EB).withValues(alpha: 0.22),
                                        shape: BoxShape.circle,
                                      ),
                                      alignment: Alignment.center,
                                      child: Container(
                                        width: 16,
                                        height: 16,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF2563EB),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Colors.white,
                                            width: 3,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: const Color(0xFF2563EB).withValues(alpha: 0.5),
                                              blurRadius: 8,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                        if (_showFacilities &&
                            !zoomedInForClinics &&
                            _selectedFacility == null)
                          Positioned(
                            top: 10,
                            left: 0,
                            right: 0,
                            child: Center(
                              child: GestureDetector(
                                onTap: _openClinicSearch,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.72),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.zoom_in_rounded,
                                          color: Colors.white, size: 15),
                                      SizedBox(width: 6),
                                      Text(
                                        'Zoom in for clinic icons or tap to search',
                                        style: TextStyle(
                                            color: Colors.white, fontSize: 11),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (_tileErrorMsg != null)
                          Positioned(
                            top: 8,
                            left: 8,
                            right: 8,
                            child: Material(
                              color: Colors.red.shade900,
                              borderRadius: BorderRadius.circular(10),
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: Text('Map tile error: $_tileErrorMsg',
                                    style: const TextStyle(
                                        color: Colors.white, fontSize: 11),
                                    maxLines: 2),
                              ),
                            ),
                          ),
                        Positioned(
                          right: 10,
                          bottom: _selectedFacility != null ? 210 : 48,
                          child: Column(
                            children: [
                              FloatingActionButton.small(
                                heroTag: 'zoom_in',
                                onPressed: () => _zoomBy(1.2),
                                child: const Icon(Icons.add),
                              ),
                              const SizedBox(height: 6),
                              FloatingActionButton.small(
                                heroTag: 'zoom_out',
                                onPressed: () => _zoomBy(-1.2),
                                child: const Icon(Icons.remove),
                              ),
                              const SizedBox(height: 6),
                              FloatingActionButton.small(
                                heroTag: 'reset_sarawak',
                                onPressed: () =>
                                    _focusOn(const LatLng(2.6, 112.4), 6.5),
                                tooltip: 'Sarawak Overview',
                                child: const Icon(Icons.public_rounded),
                              ),
                              const SizedBox(height: 6),
                              FloatingActionButton.small(
                                heroTag: 'focus_my_location',
                                onPressed: _locatingMe ? null : _goToMyLocation,
                                tooltip: 'My Live Location',
                                child: _locatingMe
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.my_location_rounded),
                              ),
                            ],
                          ),
                        ),
                        // Floating Clinic Info Bar (Name, Location, Phone, Directions, Call)
                        if (_selectedFacility != null)
                          Positioned(
                            left: 12,
                            right: 12,
                            bottom: 12,
                            child: FadeSlideIn(
                              key: ValueKey(_selectedFacility!.id),
                              offsetY: 24,
                              child: _buildClinicInfoBar(_selectedFacility!),
                            ),
                          )
                        else
                          Positioned(
                            left: 10,
                            bottom: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.black.withValues(alpha: 0.78)
                                    : Colors.white.withValues(alpha: 0.94),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _legendDot(const Color(0xFF10B981), 'Low'),
                                  const SizedBox(width: 8),
                                  _legendDot(const Color(0xFFF59E0B), 'Med'),
                                  const SizedBox(width: 8),
                                  _legendDot(const Color(0xFFEF4444), 'High'),
                                  if (_showFacilities) ...[
                                    const SizedBox(width: 8),
                                    _legendDot(const Color(0xFFE11D48), 'Hosp'),
                                    const SizedBox(width: 6),
                                    _legendDot(const Color(0xFF2563EB), 'KK'),
                                  ],
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _legendDot(Color c, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 3),
        Text(label,
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
      ],
    );
  }

  void _showDistrictSheet(DistrictRisk d) {
    final color = _riskColor(d.riskLevel);
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.location_on_rounded, color: color, size: 28),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('${d.district}, Sarawak',
                      style: const TextStyle(
                          fontSize: 19, fontWeight: FontWeight.bold)),
                ),
                StatusPill(label: '${d.riskLevel.toUpperCase()} RISK', color: color),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                    child: _MetricBox(
                        label: 'Risk Index',
                        value: '${d.riskScore} / 100',
                        color: color)),
                const SizedBox(width: 10),
                Expanded(
                    child: _MetricBox(
                        label: 'Active Reports',
                        value: '${d.activeReports}',
                        color: Colors.deepPurple)),
              ],
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: d.riskScore / 100.0,
              color: color,
              minHeight: 8,
              borderRadius: BorderRadius.circular(6),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(_riskAdvice(d.riskLevel),
                  style: const TextStyle(fontSize: 12)),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _focusOn(LatLng(d.centerLat, d.centerLon), 11.5);
                    },
                    icon: const Icon(Icons.zoom_in_rounded),
                    label: const Text('Zoom Here'),
                  ),
                ),
                if (widget.onViewDistrictReports != null) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        widget.onViewDistrictReports!(d.district);
                      },
                      icon: const Icon(Icons.list_alt_rounded),
                      label: const Text('View Reports'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showPinSheet(AnonymizedPin p) {
    final full = _fullReports.where((r) => r.id == p.id).firstOrNull;
    final matchingDistrict =
        _districts.where((d) => d.district == p.district).firstOrNull;

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.warning_amber_rounded,
                    color: Colors.deepPurple.shade600, size: 28),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(p.title,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Location: ${p.district} (Grid ${p.publicLatitude}, ${p.publicLongitude})\n'
              'Area Risk: ${matchingDistrict?.riskScore ?? "-"} / 100 (${matchingDistrict?.riskLevel ?? "-"})',
              style: const TextStyle(fontSize: 13),
            ),
            if (full != null) ...[
              const SizedBox(height: 10),
              Text(full.description),
              const SizedBox(height: 8),
              Text(
                'Comments: ${full.commentCount}/${full.maxComments} • ${full.photoNotice}',
                style: const TextStyle(fontSize: 12),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  if (widget.onViewDistrictReports != null) {
                    widget.onViewDistrictReports!(p.district);
                  }
                },
                child: const Text('Open Tasks & Reports'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricBox extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _MetricBox({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 4),
          Text(value,
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.bold, color: color)),
        ],
      ),
    );
  }
}