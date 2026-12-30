import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/api_config.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/calendar_service.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  int _viewMode = 0; // 0 = Hazards, 1 = Community Activities
  bool _onlyMyDistrict = true;
  bool _loading = true;
  String? _error;
  List<HazardReport> _reports = [];
  List<CommunityTaskItem> _tasks = [];

  @override
  void initState() {
    super.initState();
    _loadAll();
    ApiService.instance.dataVersion.addListener(_loadAll);
  }

  @override
  void dispose() {
    ApiService.instance.dataVersion.removeListener(_loadAll);
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final myDist = ApiService.instance.currentUser?.registeredDistrict;
      final repList = await ApiService.instance.fetchPublicReports();
      final taskList = await ApiService.instance.fetchCommunityTasks(
        district: _onlyMyDistrict ? myDist : null,
      );
      if (!mounted) return;
      setState(() {
        _reports = repList;
        _tasks = taskList;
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

  Future<void> _handleRsvpYes(CommunityTaskItem t) async {
    try {
      await ApiService.instance.rsvpCommunityTask(t.id, 'yes');
      if (!mounted) return;
      await _loadAll();
      if (!mounted) return;

      final addCal = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.calendar_month, color: Colors.teal, size: 36),
          title: const Text('Add Activity to Phone Calendar?'),
          content: Text(
            'You have joined "${t.title}" in ${t.targetDistrict}.\n'
            'Scheduled Time: ${t.scheduledAt ?? "Flexible"}\n\n'
            'Save this event into your phone\'s real Calendar app as a reminder?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('No Thanks'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.event_available),
              label: const Text('Yes, Add to Calendar'),
            ),
          ],
        ),
      );

      if (addCal == true) {
        DateTime? parsedDate;
        if (t.scheduledAt != null && t.scheduledAt!.isNotEmpty) {
          parsedDate = DateTime.tryParse(t.scheduledAt!.replaceFirst(' ', 'T'));
        }
        await CalendarService.addTaskToDeviceCalendar(
          title: t.title,
          description: t.description,
          location: t.targetDistrict,
          scheduledAt: parsedDate,
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _handleRsvpNo(CommunityTaskItem t) async {
    try {
      await ApiService.instance.rsvpCommunityTask(t.id, 'no');
      await _loadAll();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _openCreateHazardDialog() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _CreateReportSheet(),
    );
    if (created == true) _loadAll();
  }

  Future<void> _openComments(HazardReport report) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CommentsSheet(report: report, onChanged: _loadAll),
    );
  }

  Future<void> _openFlagDialog(HazardReport report) async {
    final messenger = ScaffoldMessenger.of(context);
    final msg = await showDialog<String>(
      context: context,
      builder: (_) => _FlagReportDialog(reportId: report.id),
    );
    if (msg != null && msg.isNotEmpty && mounted) {
      messenger.showSnackBar(SnackBar(content: Text(msg)));
      _loadAll();
    }
  }

  Future<void> _openTaskDetail(CommunityTaskItem task) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _TaskDetailSheet(task: task, onChanged: _loadAll),
    );
  }

  @override
  Widget build(BuildContext context) {
    final myDist = ApiService.instance.currentUser?.registeredDistrict ?? 'Sarawak';

    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: SegmentedButton<int>(
              segments: [
                ButtonSegment(
                  value: 0,
                  label: Text('Hazards (${_reports.length})'),
                  icon: const Icon(Icons.report_problem_outlined),
                ),
                ButtonSegment(
                  value: 1,
                  label: Text('Action Tasks (${_tasks.length})'),
                  icon: const Icon(Icons.event_available_outlined),
                ),
              ],
              selected: {_viewMode},
              onSelectionChanged: (s) => setState(() => _viewMode = s.first),
            ),
          ),
          if (_viewMode == 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: Text('My District ($myDist)', style: const TextStyle(fontSize: 11)),
                    selected: _onlyMyDistrict,
                    onSelected: (v) {
                      setState(() => _onlyMyDistrict = v);
                      _loadAll();
                    },
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('All Sarawak', style: TextStyle(fontSize: 11)),
                    selected: !_onlyMyDistrict,
                    onSelected: (v) {
                      setState(() => _onlyMyDistrict = !v);
                      _loadAll();
                    },
                  ),
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadAll,
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? ListView(
                          padding: const EdgeInsets.all(20),
                          children: [
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            FilledButton(onPressed: _loadAll, child: const Text('Retry')),
                          ],
                        )
                      : _viewMode == 0
                          ? _buildHazardsList()
                          : _buildTasksList(),
            ),
          ),
        ],
      ),
      floatingActionButton: _viewMode == 0
          ? FloatingActionButton.extended(
              onPressed: _openCreateHazardDialog,
              icon: const Icon(Icons.add_a_photo_outlined),
              label: const Text('Report Hazard'),
            )
          : null,
    );
  }

  Widget _buildHazardsList() {
    if (_reports.isEmpty) {
      return ListView(
        children: const [
          SizedBox(height: 60),
          Icon(Icons.report_off_outlined, size: 48),
          SizedBox(height: 12),
          Text('No hazard reports yet. Tap + to report stagnant water.', textAlign: TextAlign.center),
        ],
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: _reports.length,
      itemBuilder: (_, idx) {
        final r = _reports[idx];
        final isVerified = r.status == 'verified';

        return Card(
          clipBehavior: Clip.antiAlias,
          margin: const EdgeInsets.only(bottom: 14),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: isVerified ? Colors.green.shade700 : Colors.orange.shade800,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        isVerified ? '✓ APPROVED' : 'PENDING APPROVAL',
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                    const Spacer(),
                    Text('${r.district} (${r.publicLatitude}, ${r.publicLongitude})',
                        style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                  ],
                ),
                const SizedBox(height: 8),
                Text(r.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(r.description),
                // 审核通过后展示现场真实多媒体照片
                if (r.photoUrl != null && r.photoUrl!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      '${ApiConfig.baseUrl}${r.photoUrl}',
                      height: 160,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Text('Could not load verified photo'),
                    ),
                  ),
                ] else if (r.hasPhoto) ...[
                  const SizedBox(height: 6),
                  const Text('Photo pending Admin approval', style: TextStyle(fontSize: 11, color: Colors.orange)),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      avatar: Icon(r.isLocked ? Icons.lock : Icons.comment_outlined, size: 15, color: r.isLocked ? Colors.grey : Colors.teal),
                      label: Text('${r.commentCount}/${r.maxComments} Comments', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                      onPressed: () => _openComments(r),
                    ),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      avatar: const Icon(Icons.flag_outlined, size: 15, color: Colors.orange),
                      label: const Text('Flag', style: TextStyle(fontSize: 11)),
                      onPressed: () => _openFlagDialog(r),
                    ),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(r.photoNotice, style: const TextStyle(fontSize: 11)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTasksList() {
    if (_tasks.isEmpty) {
      return ListView(
        children: const [
          SizedBox(height: 60),
          Icon(Icons.event_busy_outlined, size: 48),
          SizedBox(height: 12),
          Text('No community activities scheduled for this filter yet.', textAlign: TextAlign.center),
        ],
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: _tasks.length,
      itemBuilder: (_, idx) {
        final t = _tasks[idx];
        final isUrgent = t.priority == 'urgent';
        final isJoined = t.myResponse == 'yes';
        final isDeclined = t.myResponse == 'no';

        return Card(
          clipBehavior: Clip.antiAlias,
          margin: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (t.bannerUrl != null && t.bannerUrl!.isNotEmpty)
                Image.network(
                  '${ApiConfig.baseUrl}${t.bannerUrl}',
                  height: 140,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(),
                ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: isUrgent ? Colors.red.shade700 : Colors.teal.shade700,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${t.targetDistrict.toUpperCase()} • ${isUrgent ? "URGENT" : "ACTIVITY"}',
                            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '👥 ${t.yesCount} Joined • ${t.noCount} No',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.teal),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(t.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(Icons.calendar_today, size: 14, color: Colors.orange),
                        const SizedBox(width: 6),
                        Text(
                          'Scheduled: ${t.scheduledAt ?? "Flexible / Anytime"}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.orange),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(t.description),
                    if (t.pdfUrl != null && t.pdfUrl!.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse('${ApiConfig.baseUrl}${t.pdfUrl}'), mode: LaunchMode.externalApplication), icon: const Icon(Icons.picture_as_pdf, color: Colors.redAccent, size: 18), label: const Text('View PDF Attachment')),
                    ],
                    const Divider(height: 20),
                    const Text('Will you join this activity?', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: isJoined ? Colors.green.shade700 : Colors.teal,
                            ),
                            onPressed: () => _handleRsvpYes(t),
                            icon: Icon(isJoined ? Icons.check_circle : Icons.check, size: 18),
                            label: Text(isJoined ? 'Joined (Yes) ✓' : 'Yes, Join'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: isDeclined ? Colors.red : null,
                            ),
                            onPressed: () => _handleRsvpNo(t),
                            icon: Icon(isDeclined ? Icons.cancel : Icons.close, size: 18),
                            label: Text(isDeclined ? 'Declined (No)' : 'No'),
                          ),
                        ),
                      ],
                    ),
                    if (isJoined) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextButton.icon(
                              onPressed: () => _openTaskDetail(t),
                              icon: const Icon(Icons.camera_alt_outlined, size: 16),
                              label: const Text('Submit Clean-up Proof'),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () {
                              final dt = t.scheduledAt != null
                                  ? DateTime.tryParse(t.scheduledAt!.replaceFirst(' ', 'T'))
                                  : null;
                              CalendarService.addTaskToDeviceCalendar(
                                title: t.title,
                                description: t.description,
                                location: t.targetDistrict,
                                scheduledAt: dt,
                              );
                            },
                            icon: const Icon(Icons.event, size: 16),
                            label: const Text('Add Calendar'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TaskDetailSheet extends StatefulWidget {
  final CommunityTaskItem task;
  final VoidCallback onChanged;

  const _TaskDetailSheet({required this.task, required this.onChanged});

  @override
  State<_TaskDetailSheet> createState() => _TaskDetailSheetState();
}

class _TaskDetailSheetState extends State<_TaskDetailSheet> {
  final _notesCtrl = TextEditingController();
  XFile? _proofPhoto;
  bool _busy = false;

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitCompletion() async {
    final notes = _notesCtrl.text.trim();
    if (notes.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please describe the clean-up actions taken (min 6 chars).')),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await ApiService.instance.submitTaskCompletion(
        taskId: widget.task.id,
        notes: notes,
        photoPath: _proofPhoto?.path,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res['message']?.toString() ?? 'Submitted!')),
      );
      Navigator.pop(context);
      widget.onChanged();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.task;
    return Padding(
      padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text('Scheduled: ${t.scheduledAt ?? "Flexible"} • ${t.targetDistrict}'),
            const Divider(height: 18),
            const Text('Submit Clean-up Completion Proof:', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            TextField(
              controller: _notesCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Actions taken (e.g. Cleared 3 stagnant drums)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () async {
                final picker = ImagePicker();
                final file = await picker.pickImage(source: ImageSource.camera, imageQuality: 85);
                if (file != null && mounted) setState(() => _proofPhoto = file);
              },
              icon: const Icon(Icons.camera_alt_outlined),
              label: Text(_proofPhoto != null ? 'Photo Captured ✓' : 'Take Proof Photo (Optional)'),
            ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _busy ? null : _submitCompletion,
              child: const Text('Submit Task for Admin Approval'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateReportSheet extends StatefulWidget {
  const _CreateReportSheet();

  @override
  State<_CreateReportSheet> createState() => _CreateReportSheetState();
}

class _CreateReportSheetState extends State<_CreateReportSheet> {
  static const _districts = [
    'Kuching', 'Samarahan', 'Serian', 'Sri Aman', 'Betong', 'Sarikei',
    'Sibu', 'Mukah', 'Kapit', 'Bintulu', 'Miri', 'Limbang',
  ];

  static const Map<String, List<double>> _districtCenters = {
    'Kuching': [1.5533, 110.3592],
    'Samarahan': [1.4628, 110.4917],
    'Serian': [1.1670, 110.5670],
    'Sri Aman': [1.2376, 111.4621],
    'Betong': [1.4119, 111.5256],
    'Sarikei': [2.1292, 111.5225],
    'Sibu': [2.2873, 111.8305],
    'Mukah': [2.8982, 112.0933],
    'Kapit': [2.0156, 112.9331],
    'Bintulu': [3.1713, 113.0419],
    'Miri': [4.3995, 113.9914],
    'Limbang': [4.7506, 115.0081],
  };

  void _syncCoordsToDistrict(String d) {
    final c = _districtCenters[d];
    if (c != null) {
      _lat = c[0];
      _lon = c[1];
    }
  }

  String _nearestDistrict(double lat, double lon) {
    String best = _district;
    double bestD = double.infinity;
    _districtCenters.forEach((name, c) {
      final dl = lat - c[0];
      final dn = lon - c[1];
      final dist = dl * dl + dn * dn;
      if (dist < bestD) { bestD = dist; best = name; }
    });
    return best;
  }

  String _district = ApiService.instance.currentUser?.registeredDistrict ?? 'Kuching';
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  double _lat = 1.5533;
  double _lon = 110.3592;
  bool _gpsFetched = false;
  bool _fetchingGps = false;
  bool _submitting = false;
  String? _formError;
  String? _gpsMessage;
  XFile? _pickedPhoto;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchGps() async {
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.my_location, color: Colors.teal, size: 36),
        title: const Text('Location Usage Disclosure'),
        content: const Text(
          'Sarawak Dengue Guard accesses your location solely to fill coordinates for this report.\n\n'
          'Coordinates are fuzz-rounded to protect your privacy. Background tracking is never performed.',
          style: TextStyle(fontSize: 12),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Agree & Continue')),
        ],
      ),
    );
    if (proceed != true) return;

    setState(() { _fetchingGps = true; _gpsMessage = 'Locating GPS...'; });
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) throw Exception('GPS is turned off on device.');
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        throw Exception('Location permission denied.');
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium),
      ).timeout(const Duration(seconds: 8));
      if (!mounted) return;
      setState(() {
        _lat = pos.latitude;
        _lon = pos.longitude;
        _district = _nearestDistrict(pos.latitude, pos.longitude);
        _gpsFetched = true;
        _fetchingGps = false;
        _gpsMessage = 'Live GPS locked!';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _fetchingGps = false;
        _gpsMessage = 'Using Sarawak fallback (${e.toString().replaceFirst("Exception: ", "")})';
      });
    }
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final file = await picker.pickImage(source: source, maxWidth: 1600, imageQuality: 85);
      if (file != null && mounted) setState(() => _pickedPhoto = file);
    } catch (e) {
      if (!mounted) return;
      setState(() => _formError = 'Could not access camera/gallery: $e');
    }
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    final desc = _descCtrl.text.trim();
    if (title.length < 4) {
      setState(() => _formError = 'Hazard Title must be at least 4 characters.');
      return;
    }
    if (desc.length < 8) {
      setState(() => _formError = 'Description must be at least 8 characters.');
      return;
    }
    setState(() { _submitting = true; _formError = null; });
    try {
      final res = await ApiService.instance.submitHazardReport(
        district: _district,
        title: title,
        description: desc,
        latitude: _lat,
        longitude: _lon,
        photoPath: _pickedPhoto?.path,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(res['message']?.toString() ?? 'Submitted!')));
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() { _formError = e.toString().replaceFirst('Exception: ', ''); });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Submit Dengue Hazard Report', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _district,
              decoration: const InputDecoration(labelText: 'District', border: OutlineInputBorder()),
              items: _districts.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(),
              onChanged: (v) { if (v != null) setState(() { _district = v; if (!_gpsFetched) _syncCoordsToDistrict(v); }); },
            ),
            const SizedBox(height: 10),
            TextField(controller: _titleCtrl, decoration: const InputDecoration(labelText: 'Hazard Title', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: _descCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Description (min 8 chars)', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('GPS: ${_lat.toStringAsFixed(4)}, ${_lon.toStringAsFixed(4)}${_gpsFetched ? " (Live)" : " (Default)"}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      if (_gpsMessage != null) Text(_gpsMessage!, style: const TextStyle(fontSize: 11, color: Colors.teal)),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _fetchingGps ? null : _fetchGps,
                  icon: const Icon(Icons.my_location, size: 18),
                  label: Text(_fetchingGps ? 'Locating...' : 'Get GPS'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: OutlinedButton.icon(onPressed: () => _pickPhoto(ImageSource.camera), icon: const Icon(Icons.camera_alt_outlined), label: const Text('Camera'))),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton.icon(onPressed: () => _pickPhoto(ImageSource.gallery), icon: const Icon(Icons.photo_library_outlined), label: const Text('Gallery'))),
              ],
            ),
            if (_formError != null) ...[
              const SizedBox(height: 10),
              Container(padding: const EdgeInsets.all(10), color: Colors.red.shade50, child: Text(_formError!, style: TextStyle(color: Colors.red.shade800, fontSize: 12))),
            ],
            const SizedBox(height: 14),
            FilledButton(onPressed: _submitting ? null : _submit, child: const Text('Submit Anonymized Report')),
          ],
        ),
      ),
    );
  }
}
class _CommentsSheet extends StatefulWidget {
  final HazardReport report;
  final VoidCallback onChanged;

  const _CommentsSheet({required this.report, required this.onChanged});

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final _ctrl = TextEditingController();
  bool _loading = true;
  bool _sending = false;
  bool _isLocked = false;
  int _count = 0;
  int _max = 5;
  String? _error;
  List<ReportComment> _items = [];

  @override
  void initState() {
    super.initState();
    _isLocked = widget.report.isLocked;
    _count = widget.report.commentCount;
    _max = widget.report.maxComments;
    _loadComments();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _loadComments() async {
    setState(() { _loading = true; _error = null; });
    try {
      final res = await ApiService.instance.fetchComments(widget.report.id);
      if (!mounted) return;
      setState(() {
        _isLocked = res.isLocked;
        _count = res.commentCount;
        _max = res.maxComments;
        _items = res.items;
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

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.length < 2) {
      setState(() => _error = 'Comment must be at least 2 characters.');
      return;
    }
    setState(() { _sending = true; _error = null; });
    try {
      await ApiService.instance.addComment(widget.report.id, text);
      _ctrl.clear();
      await _loadComments();
      widget.onChanged();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 6,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.forum_outlined, color: Colors.teal),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.report.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    _isLocked ? 'Locked ($_count/$_max)' : '$_count/$_max',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const Divider(height: 16),
            Flexible(
              child: _loading
                  ? const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
                  : _items.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 28),
                          child: Text(
                            'No comments yet. Share a helpful update anonymously!',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 13),
                          ),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          itemCount: _items.length,
                          itemBuilder: (_, idx) {
                            final item = _items[idx];
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(Icons.person_outline, size: 14, color: Colors.teal),
                                        const SizedBox(width: 4),
                                        Text(item.authorDisplay, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.teal)),
                                        const Spacer(),
                                        Text(item.createdAt, style: TextStyle(fontSize: 10, color: Colors.grey.shade600)),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(item.commentText, style: const TextStyle(fontSize: 13)),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
            ],
            const SizedBox(height: 10),
            if (_isLocked)
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.lock, size: 15, color: Colors.orange),
                    const SizedBox(width: 6),
                    Text('Thread locked (maximum $_max comments reached).', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  ],
                ),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      maxLength: 500,
                      decoration: const InputDecoration(
                        hintText: 'Write an anonymous comment...',
                        isDense: true,
                        counterText: '',
                      ),
                      onSubmitted: (_) => _sending ? null : _send(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _sending ? null : _send,
                    child: _sending
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.send_rounded, size: 18),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _FlagReportDialog extends StatefulWidget {
  final int reportId;
  const _FlagReportDialog({required this.reportId});

  @override
  State<_FlagReportDialog> createState() => _FlagReportDialogState();
}

class _FlagReportDialogState extends State<_FlagReportDialog> {
  final _reasonCtrl = TextEditingController();
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _reasonCtrl.text.trim();
    if (reason.length < 5) {
      setState(() => _err = 'Please enter at least 5 characters.');
      return;
    }
    setState(() { _busy = true; _err = null; });
    try {
      final res = await ApiService.instance.flagFakeReport(widget.reportId, reason);
      if (!mounted) return;
      Navigator.pop(context, res['message']?.toString() ?? 'Report flagged for review.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _err = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Flag Fake / Abusive Report'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _reasonCtrl,
            maxLines: 3,
            maxLength: 300,
            decoration: const InputDecoration(
              labelText: 'Reason (min 5 chars)',
              hintText: 'e.g. Wrong location or unrelated photo',
            ),
          ),
          if (_err != null) ...[
            const SizedBox(height: 6),
            Text(_err!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Submit Flag'),
        ),
      ],
    );
  }
}