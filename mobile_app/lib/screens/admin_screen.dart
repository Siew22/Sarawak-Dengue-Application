import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/api_config.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_service.dart';

/// VIEW 1: 方案一专属「社区防蚊活动与任务指派/验收中心」
class AdminActivityAssignView extends StatefulWidget {
  const AdminActivityAssignView({super.key});

  @override
  State<AdminActivityAssignView> createState() =>
      _AdminActivityAssignViewState();
}

class _AdminActivityAssignViewState extends State<AdminActivityAssignView> {
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _assignUserCtrl = TextEditingController();
  String _district = 'Kuching';
  String _priority = 'normal';
  DateTime _selectedDate = DateTime.now().add(const Duration(days: 1));
  TimeOfDay _selectedTime = const TimeOfDay(hour: 9, minute: 0);

  bool _loading = true;
  bool _submitting = false;
  List<AdminTaskItem> _tasks = [];
  XFile? _bannerPhoto;
  String? _pdfPath;
  String? _pdfName;

  @override
  void initState() {
    super.initState();
    final ad = ApiService.instance.currentUser?.registeredDistrict ?? 'Kuching';
    if (ad != 'Sarawak') _district = ad;
    _load();
    ApiService.instance.dataVersion.addListener(_load);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _assignUserCtrl.dispose();
    ApiService.instance.dataVersion.removeListener(_load);
    super.dispose();
  }

  String _formattedDateTime() {
    final y = _selectedDate.year.toString().padLeft(4, '0');
    final m = _selectedDate.month.toString().padLeft(2, '0');
    final d = _selectedDate.day.toString().padLeft(2, '0');
    final hh = _selectedTime.hour.toString().padLeft(2, '0');
    final mm = _selectedTime.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm:00';
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = picked);
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTime,
    );
    if (picked != null && mounted) {
      setState(() => _selectedTime = picked);
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await ApiService.instance.adminFetchCommunityTasks();
      if (!mounted) return;
      setState(() {
        _tasks = list;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createTask() async {
    final title = _titleCtrl.text.trim();
    final desc = _descCtrl.text.trim();
    if (title.length < 4 || desc.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Please enter valid task title and description.')),
      );
      return;
    }
    setState(() => _submitting = true);
    try {
      final res = await ApiService.instance.adminCreateCommunityTask(
        title: title,
        district: _district,
        description: desc,
        priority: _priority,
        assignedToUsername: _assignUserCtrl.text.trim().isEmpty
            ? null
            : _assignUserCtrl.text.trim(),
        scheduledAt: _formattedDateTime(),
        bannerPhotoPath: _bannerPhoto?.path,
        pdfPath: _pdfPath,
      );
      _titleCtrl.clear();
      _descCtrl.clear();
      _assignUserCtrl.clear();
      setState(() { _bannerPhoto = null; _pdfPath = null; _pdfName = null; });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(res['message']?.toString() ?? 'Activity published!')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _approve(int id) async {
    try {
      final res = await ApiService.instance.adminApproveCommunityTask(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res['message']?.toString() ?? 'Approved!')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendingSubmissions =
        _tasks.where((t) => t.status == 'submitted').toList();

    return RefreshIndicator(
      onRefresh: _load,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.add_task, color: Colors.teal),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text('Publish / Assign Community Activity',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Set activity date/time & target district. Residents in that district will get notified and can tap Yes/No (and add to their phone calendar).',
                          style: TextStyle(fontSize: 12),
                        ),
                        const Divider(height: 18),
                        TextField(
                          controller: _titleCtrl,
                          decoration: const InputDecoration(
                            labelText:
                                'Activity Title (e.g. Tabuan Jaya Gotong-Royong)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                value: _district,
                                decoration: const InputDecoration(
                                    labelText: 'Target District',
                                    border: OutlineInputBorder(),
                                    isDense: true),
                                items: [
                                  'Kuching',
                                  'Samarahan',
                                  'Serian',
                                  'Sri Aman',
                                  'Betong',
                                  'Sarikei',
                                  'Sibu',
                                  'Mukah',
                                  'Kapit',
                                  'Bintulu',
                                  'Miri',
                                  'Limbang'
                                ]
                                    .map((d) => DropdownMenuItem(
                                        value: d, child: Text(d)))
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) setState(() => _district = v);
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                value: _priority,
                                decoration: const InputDecoration(
                                    labelText: 'Priority',
                                    border: OutlineInputBorder(),
                                    isDense: true),
                                items: const [
                                  DropdownMenuItem(
                                      value: 'normal', child: Text('Normal')),
                                  DropdownMenuItem(
                                      value: 'urgent', child: Text('Urgent')),
                                ],
                                onChanged: (v) {
                                  if (v != null) setState(() => _priority = v);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _pickDate,
                                icon:
                                    const Icon(Icons.calendar_today, size: 16),
                                label: Text(
                                  '${_selectedDate.year}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _pickTime,
                                icon: const Icon(Icons.access_time, size: 16),
                                label: Text(_selectedTime.format(context)),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _assignUserCtrl,
                          decoration: const InputDecoration(
                            labelText:
                                'Specific Username (Leave blank = broadcast to district)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _descCtrl,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Meeting Point & Clean-up Details',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  final picker = ImagePicker();
                                  final file = await picker.pickImage(
                                    source: ImageSource.gallery,
                                    imageQuality: 85,
                                  );
                                  if (file != null && mounted) {
                                    setState(() => _bannerPhoto = file);
                                  }
                                },
                                icon: const Icon(Icons.photo_library_outlined, size: 18),
                                label: Text(_bannerPhoto != null ? 'Poster Attached ✓ (Gallery)' : 'Attach Poster / Photo (Gallery)'),
                              ),
                            ),
                            if (_bannerPhoto != null)
                              IconButton(
                                onPressed: () => setState(() => _bannerPhoto = null),
                                icon: const Icon(Icons.close, color: Colors.red),
                                tooltip: 'Remove Poster',
                              ),
                          ],
                        ),
                        if (_bannerPhoto != null) ...[
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.file(
                              File(_bannerPhoto!.path),
                              height: 120,
                              width: double.infinity,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Row(children: [Expanded(child: OutlinedButton.icon(onPressed: () async { final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']); if (res != null && res.files.single.path != null && mounted) setState(() { _pdfPath = res.files.single.path; _pdfName = res.files.single.name; }); }, icon: const Icon(Icons.picture_as_pdf_outlined, color: Colors.redAccent, size: 18), label: Text(_pdfName != null ? 'PDF: ' : 'Attach PDF Document', overflow: TextOverflow.ellipsis))), if (_pdfPath != null) IconButton(onPressed: () => setState(() { _pdfPath = null; _pdfName = null; }), icon: const Icon(Icons.close, color: Colors.red))]),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _submitting ? null : _createTask,
                            icon: const Icon(Icons.send),
                            label: Text(_submitting
                                ? 'Publishing...'
                                : 'Publish & Notify District'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                    'Pending Volunteer Submissions (${pendingSubmissions.length})',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (pendingSubmissions.isEmpty)
                  const Card(
                      child: Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                              'No completion reports awaiting review.')))
                else
                  ...pendingSubmissions.map((t) => Card(
                        color: Colors.orange.withValues(alpha: 0.1),
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('#${t.id} ${t.title}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                              Text(
                                  'District: ${t.targetDistrict} | Volunteer: ${t.claimedUsername ?? "Anonymous"}',
                                  style: const TextStyle(fontSize: 12)),
                              const SizedBox(height: 6),
                              Text('Report: ${t.completionNotes}',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600)),
                              const SizedBox(height: 8),
                              FilledButton.tonalIcon(
                                onPressed: () => _approve(t.id),
                                icon: const Icon(Icons.verified),
                                label: const Text(
                                    'Approve & Mark Resolved (RL +1.5)'),
                              ),
                            ],
                          ),
                        ),
                      )),
                const SizedBox(height: 14),
                Text('Published Activities & Headcount (${_tasks.length})',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ..._tasks.map((t) => Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text('#${t.id} ${t.title}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14)),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.green.shade700,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '${t.yesCount} JOINED (YES)',
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ),
                            if (t.bannerUrl != null && t.bannerUrl!.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6, bottom: 6), child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.network('${ApiConfig.baseUrl}${t.bannerUrl}', headers: const {'ngrok-skip-browser-warning': 'true'}, height: 120, width: double.infinity, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()))),
                            if (t.pdfUrl != null && t.pdfUrl!.isNotEmpty) OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse('${ApiConfig.baseUrl}${t.pdfUrl}'), mode: LaunchMode.externalApplication), icon: const Icon(Icons.picture_as_pdf, color: Colors.redAccent, size: 16), label: const Text('View PDF', style: TextStyle(fontSize: 12))),
                            const SizedBox(height: 4),
                            Text(
                                'District: ${t.targetDistrict} • Date: ${t.scheduledAt ?? "Flexible"} • Declined: ${t.noCount}',
                                style: const TextStyle(fontSize: 12)),
                            const SizedBox(height: 6),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.teal.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                t.joinedUsersList.isEmpty
                                    ? 'No residents have confirmed (Yes) yet.'
                                    : 'Confirmed Volunteers (${t.yesCount}): ${t.joinedUsersList}',
                                style: const TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )),
              ],
            ),
    );
  }
}

/// VIEW 2: 管理员专属「政府分段式管理工作台 + 官方公文一键生成与预览」
class AdminModerationAndCrawlerView extends StatefulWidget {
  const AdminModerationAndCrawlerView({super.key});

  @override
  State<AdminModerationAndCrawlerView> createState() =>
      _AdminModerationAndCrawlerViewState();
}

class _AdminModerationAndCrawlerViewState
    extends State<AdminModerationAndCrawlerView> {
  int _controlSection = 0; // 0=MOH Report, 1=Fiscal ROI, 2=Enforcement, 3=AI & Crawler
  final _staffCtrl = TextEditingController();

  bool _loading = true;
  bool _busyAction = false;
  int _modFilter = 0;

  List<AdminReportItem> _reports = [];
  List<AbuseFlagItem> _flags = [];
  List<ManagedUserItem> _users = [];
  RlDashboardData? _rl;
  FinancialRoiSummary? _roiSummary;
  Map<String, dynamic>? _officialReportData;

  @override
  void initState() {
    super.initState();
    _load();
    ApiService.instance.dataVersion.addListener(_load);
  }

  @override
  void dispose() {
    _staffCtrl.dispose();
    ApiService.instance.dataVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      try { _reports = await ApiService.instance.adminFetchReports(); } catch (_) {}
      try { _flags = await ApiService.instance.adminFetchFlags(); } catch (_) {}
      try { _users = await ApiService.instance.adminFetchUsers(); } catch (_) {}
      try { _rl = await ApiService.instance.adminFetchRlDashboard(); } catch (_) {}
      try { _roiSummary = await ApiService.instance.fetchAdminFinancialRoi(); } catch (_) {}
      try { _officialReportData = await ApiService.instance.fetchOfficialAuditReport(); } catch (_) {}
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showOfficialReportModal() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AuditPdfReportSheet(reportData: _officialReportData),
    );
  }
  Future<void> _syncCompliantWebNews() async {
    setState(() => _busyAction = true);
    try {
      final res = await ApiService.instance.adminSyncWebNews();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res["message"]?.toString() ?? "Crawl finished!")),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst("Exception: ", ""))),
      );
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _moderate(int reportId, String action) async {
    try {
      final res = await ApiService.instance.adminModerate(reportId, action);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res["message"]?.toString() ?? "Applied")),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst("Exception: ", ""))),
      );
    }
  }

  Future<void> _setRole(String role) async {
    final target = _staffCtrl.text.trim();
    if (target.length < 3) return;
    try {
      final res = await ApiService.instance.adminSetUserRole(target, role);
      if (!mounted) return;
      _staffCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res["message"]?.toString() ?? "Role updated")),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst("Exception: ", ""))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final admins = _users.where((u) => u.role == "admin").toList();
    final visibleReports = _reports;

    return Column(
      children: [
        // 方案 3：政府分段式管理工作台导航 (Segmented Command Bar)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _tabPill(0, "MOH Report", Icons.description_outlined),
                const SizedBox(width: 6),
                _tabPill(1, "Fiscal ROI", Icons.monetization_on_outlined),
                const SizedBox(width: 6),
                _tabPill(2, "Enforcement", Icons.shield_outlined),
                const SizedBox(width: 6),
                _tabPill(3, "AI Crawler & RL", Icons.policy_outlined),
              ],
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      if (_controlSection == 0) _buildMohReportSection(),
                      if (_controlSection == 1) _buildFiscalRoiSection(),
                      if (_controlSection == 2)
                        _buildEnforcementSection(visibleReports, admins),
                      if (_controlSection == 3) _buildAiCrawlerSection(),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _tabPill(int index, String label, IconData icon) {
    final selected = _controlSection == index;
    return ChoiceChip(
      avatar:
          Icon(icon, size: 16, color: selected ? Colors.white : Colors.teal),
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      selectedColor: Colors.teal.shade700,
      labelStyle: TextStyle(
        color: selected ? Colors.white : null,
        fontWeight: FontWeight.bold,
      ),
      onSelected: (_) => setState(() => _controlSection = index),
    );
  }

  // 1. 方案 4：官方 MOH 审计报告生成中心
  Widget _buildMohReportSection() {
    final summary =
        _officialReportData?["summary"] as Map<String, dynamic>? ?? {};
    final refNo =
        _officialReportData?["reference_no"] ?? "KKM/JKNS/DENGGI/2026/W50";

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          color: Colors.teal.withValues(alpha: 0.1),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Colors.teal.shade500, width: 1.2),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.verified, color: Colors.teal, size: 28),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            "One-Click Official MOH Weekly Report",
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            "Ref: $refNo",
                            style: TextStyle(
                                fontSize: 11, color: Colors.grey.shade700),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text(
                  "Instantly compiles state vector data into Sarawak Ministry of Health (KKM/JKNS) & Local Council audit format. Eliminates manual weekly paperwork for health officers.",
                  style: TextStyle(fontSize: 12),
                ),
                const Divider(height: 20),
                Row(
                  children: [
                    Expanded(
                        child: _kpiTile("Mitigated Hazards",
                            "${summary["active_hazards"] ?? 0} sites")),
                    Expanded(
                        child: _kpiTile("Community RSVPs",
                            "${summary["volunteer_rsvps"] ?? 0} volunteers")),
                    Expanded(
                        child: _kpiTile("Govt Savings",
                            "RM ${((summary["total_fiscal_avoidance_myr"] ?? 0) / 1000).toStringAsFixed(1)}k")),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _showOfficialReportModal,
                    icon: const Icon(Icons.print_outlined),
                    label: const Text("Generate & View Official MOH Bulletin"),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _kpiTile(String title, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 10, color: Colors.grey)),
        const SizedBox(height: 2),
        Text(value,
            style: const TextStyle(
                fontSize: 14, fontWeight: FontWeight.bold, color: Colors.teal)),
      ],
    );
  }

  // 2. 财政节支大屏 (B2G Fiscal & ROI)
  Widget _buildFiscalRoiSection() {
    if (_roiSummary == null) {
      return const Center(child: Text("Loading fiscal metrics..."));
    }
    return Column(
      children: [
        Card(
          color: Colors.teal.withValues(alpha: 0.1),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Colors.teal.shade600, width: 1.2),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.monetization_on_outlined, color: Colors.teal),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text("Municipal Council (B2G) & Financial ROI",
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _statCard(
                          "Annual Revenue",
                          "RM ${_roiSummary!.totalArr.toStringAsFixed(0)}",
                          Colors.teal),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _statCard(
                          "Commercial ROI",
                          "${_roiSummary!.roiPct.toStringAsFixed(0)}%",
                          Colors.green.shade800),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _statCard("Payback",
                          "${_roiSummary!.paybackMonths} mo", Colors.blue.shade800),
                    ),
                  ],
                ),
                const Divider(height: 18),
                const Text("Public Fiscal Cost Avoidance (Social ROI):",
                    style:
                        TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(
                  "• Municipal Precision Fogging Saved: RM ${_roiSummary!.foggingSaved.toStringAsFixed(0)} / yr\n"
                  "• Avoided Public Hospital Subsidies: RM ${_roiSummary!.hospitalSaved.toStringAsFixed(0)} / yr (${_roiSummary!.preventedCases} bed admissions avoided)\n"
                  "• Active Municipal Contracts (2): MBKS Kuching & SMC Sibu (RM ${_roiSummary!.b2gRevenue.toStringAsFixed(0)}/yr)",
                  style: const TextStyle(fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _statCard(String label, String value, Color c) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
          color: Colors.teal.shade50, borderRadius: BorderRadius.circular(8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 10, color: Colors.black87)),
          Text(value,
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.bold, color: c)),
        ],
      ),
    );
  }

  // 3. 执法审核与权限管理 (Enforcement & Roles)
  Widget _buildEnforcementSection(
      List<AdminReportItem> visibleReports, List<ManagedUserItem> admins) {
    final pendingList = _reports
        .where((r) => r.status != "verified" && r.status != "removed_fake")
        .toList();
    final approvedList =
        _reports.where((r) => r.status == "verified").toList();
    final removedList =
        _reports.where((r) => r.status == "removed_fake").toList();

    final currentList = _modFilter == 0
        ? pendingList
        : _modFilter == 1
            ? approvedList
            : removedList;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text("Flagged Abuse Reports (${_flags.length})",
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        if (_flags.isEmpty)
          const Card(
              child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text("No flagged reports pending review.")))
        else
          ..._flags.map((f) => Card(
                color: Colors.red.withValues(alpha: 0.1),
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text("Report #${f.reportId}: ${f.reportTitle}"),
                  subtitle: Text(
                      "Author: ${f.reportAuthorUsername} | Reason: ${f.reason}"),
                ),
              )),
        const SizedBox(height: 14),
        const Text("Hazard Moderation",
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: Text("Pending (${pendingList.length})"),
              selected: _modFilter == 0,
              onSelected: (_) => setState(() => _modFilter = 0),
            ),
            ChoiceChip(
              label: Text("Approved (${approvedList.length})"),
              selected: _modFilter == 1,
              onSelected: (_) => setState(() => _modFilter = 1),
            ),
            ChoiceChip(
              label: Text("Removed (${removedList.length})"),
              selected: _modFilter == 2,
              onSelected: (_) => setState(() => _modFilter = 2),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (currentList.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                _modFilter == 0
                    ? "All caught up! No pending reports awaiting your decision."
                    : _modFilter == 1
                        ? "No approved reports in history yet."
                        : "No removed reports in history.",
              ),
            ),
          )
        else
          ...currentList.map((r) {
            final isRemoved = r.status == "removed_fake";
            final isApproved = r.status == "verified";
            final badgeColor = isRemoved
                ? Colors.red
                : isApproved
                    ? Colors.green.shade700
                    : Colors.orange.shade800;
            final badgeLabel = isRemoved
                ? "REMOVED"
                : isApproved
                    ? "APPROVED"
                    : "PENDING";

            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text("#${r.id} ${r.title}",
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: badgeColor,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            badgeLabel,
                            style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "District: ${r.district} | Author: ${r.reporterUsername} | GPS: ${r.exactLatitude}, ${r.exactLongitude}",
                      style: const TextStyle(fontSize: 11),
                    ),
                    const SizedBox(height: 4),
                    Text(r.description, style: const TextStyle(fontSize: 12)),
                    if (r.photoUrl != null && r.photoUrl!.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          '${ApiConfig.baseUrl}${r.photoUrl}',
                          headers: ApiConfig.headers(
                              token: ApiService.instance.token, isJson: false),
                          height: 160,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              const Text("Photo unavailable",
                                  style: TextStyle(fontSize: 11)),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    if (!isApproved && !isRemoved)
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => _moderate(r.id, "remove_fake"),
                            icon: const Icon(Icons.delete_outline,
                                size: 16, color: Colors.red),
                            label: const Text("Remove Fake"),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonalIcon(
                            onPressed: () => _moderate(r.id, "approve_hazard"),
                            icon: const Icon(Icons.check_circle_outline,
                                size: 16),
                            label: const Text("Approve"),
                          ),
                        ],
                      )
                    else if (isApproved)
                      Row(
                        children: [
                          Icon(Icons.check_circle,
                              size: 16, color: Colors.green.shade700),
                          const SizedBox(width: 6),
                          const Expanded(
                            child: Text(
                              "Approved (visible to users)",
                              style: TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                          ),
                          TextButton(
                            onPressed: () => _moderate(r.id, "remove_fake"),
                            child: const Text("Move to Removed",
                                style:
                                    TextStyle(fontSize: 11, color: Colors.red)),
                          ),
                        ],
                      )
                    else
                      OutlinedButton.icon(
                        onPressed: () => _moderate(r.id, "restore_active"),
                        icon: const Icon(Icons.restore, size: 16),
                        label: const Text("Restore & Approve"),
                      ),
                  ],
                ),
              ),
            );
          }),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("Admin Access Control",
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                Text(
                    "Current Admins: ${admins.map((a) => a.username).join(", ")}",
                    style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 8),
                TextField(
                  controller: _staffCtrl,
                  decoration: const InputDecoration(
                      labelText: "Staff Username or Email",
                      border: OutlineInputBorder(),
                      isDense: true),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                        child: FilledButton.tonal(
                            onPressed: () => _setRole("admin"),
                            child: const Text("Grant Admin"))),
                    const SizedBox(width: 8),
                    Expanded(
                        child: OutlinedButton(
                            onPressed: () => _setRole("user"),
                            child: const Text("Revoke Admin"))),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAiCrawlerSection() {
    return Column(
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.policy_outlined, color: Colors.teal),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text("Compliant Web Crawler (robots.txt Verified)",
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  "Strict Policy: Verifies domain robots.txt before fetching. Ingests ONLY articles matching both 'dengue' AND 'sarawak' locality.",
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 8),
                Text(
                  "3-Day Scheduler Status: ${_rl?.lastSyncStatus ?? "Active"}\n"
                  "Next Scheduled Ingestion: ${_rl?.nextSyncAt ?? "In 3 Days"}",
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _busyAction ? null : _syncCompliantWebNews,
                  icon: const Icon(Icons.cloud_sync_outlined),
                  label: Text(_busyAction
                      ? "Checking robots.txt & Syncing..."
                      : "Sync Sarawak Dengue News Now"),
                ),
                if (_rl != null && _rl!.recentLogs.isNotEmpty) ...[
                  const Divider(height: 18),
                  const Text("Reinforcement Learning Q-Update Trail:",
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  const SizedBox(height: 6),
                  ..._rl!.recentLogs.take(4).map((l) => Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: (l.reward >= 0 ? Colors.green : Colors.red)
                              .withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                            "Ep #${l.episodeNum} [${l.district}] ${l.actionName} | Reward: ${l.reward} (Q: ${l.qBefore} → ${l.qAfter})\n${l.reason}",
                            style: const TextStyle(fontSize: 11)),
                      )),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
class _AuditPdfReportSheet extends StatefulWidget {
  final Map<String, dynamic>? reportData;
  const _AuditPdfReportSheet({required this.reportData});

  @override
  State<_AuditPdfReportSheet> createState() => _AuditPdfReportSheetState();
}

class _AuditPdfReportSheetState extends State<_AuditPdfReportSheet> {
  final _emailCtrl = TextEditingController();
  bool _openingPdf = false;
  bool _sendingEmail = false;
  String? _statusMsg;
  bool _isErr = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _openOrPrintPdf() async {
    setState(() { _openingPdf = true; _statusMsg = null; });
    try {
      final path = await ApiService.instance.createAuditPdfLink();
      if (path.isEmpty) throw Exception('Failed to generate PDF link.');
      final fullUrl = '${ApiConfig.baseUrl}$path';
      final ok = await launchUrl(Uri.parse(fullUrl), mode: LaunchMode.externalApplication);
      if (!ok) throw Exception('Could not open PDF viewer.');
      if (!mounted) return;
      setState(() {
        _statusMsg = 'PDF opened! Use the viewer menu to Save, Share or Print.';
        _isErr = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMsg = e.toString().replaceFirst('Exception: ', '');
        _isErr = true;
      });
    } finally {
      if (mounted) setState(() => _openingPdf = false);
    }
  }

  Future<void> _sendPdfToEmail() async {
    final email = _emailCtrl.text.trim();
    final valid = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);
    if (!valid) {
      setState(() {
        _statusMsg = 'Please enter a valid email address.';
        _isErr = true;
      });
      return;
    }
    setState(() { _sendingEmail = true; _statusMsg = null; });
    try {
      final res = await ApiService.instance.emailAuditPdfReport(email);
      if (!mounted) return;
      setState(() {
        _statusMsg = res['message']?.toString() ?? 'PDF report sent to $email!';
        _isErr = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMsg = e.toString().replaceFirst('Exception: ', '');
        _isErr = true;
      });
    } finally {
      if (mounted) setState(() => _sendingEmail = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final refNo = widget.reportData?['reference_no']?.toString() ?? 'SDG AUDIT';
    final summary = widget.reportData?['summary'] as Map<String, dynamic>? ?? {};
    final cs = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, MediaQuery.of(context).viewInsets.bottom + 22),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.picture_as_pdf_rounded, color: Colors.redAccent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Official Audit PDF Report',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                      Text('Ref: $refNo', style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  _miniStat('Hazards', '${summary['active_hazards'] ?? 0}'),
                  _miniStat('Resolved', '${summary['resolved_tasks'] ?? 0}'),
                  _miniStat('RSVPs', '${summary['volunteer_rsvps'] ?? 0}'),
                  _miniStat('Savings', 'RM ${(((summary['total_fiscal_avoidance_myr'] as num?)?.toDouble() ?? 0) / 1000).toStringAsFixed(1)}k'),
                ],
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.tonalIcon(
              onPressed: _openingPdf ? null : _openOrPrintPdf,
              icon: _openingPdf
                  ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.print_rounded, size: 18),
              label: Text(_openingPdf ? 'Generating PDF...' : 'Open / Print A4 PDF'),
            ),
            const Divider(height: 24),
            const Text('Send Real PDF to Email', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            const SizedBox(height: 4),
            Text(
              'Manually enter your own email address below. The PDF will be attached and sent directly.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Recipient Email Address',
                hintText: 'e.g. yourname@gmail.com',
                prefixIcon: Icon(Icons.email_outlined),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _sendingEmail ? null : _sendPdfToEmail,
              icon: _sendingEmail
                  ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.send_rounded, size: 18),
              label: Text(_sendingEmail ? 'Sending PDF Email...' : 'Send PDF to Email'),
            ),
            if (_statusMsg != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: (_isErr ? Colors.red : Colors.teal).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _statusMsg!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _isErr ? Colors.redAccent : Colors.teal,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _miniStat(String label, String val) {
    return Expanded(
      child: Column(
        children: [
          Text(val, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.teal)),
          Text(label, style: const TextStyle(fontSize: 10)),
        ],
      ),
    );
  }
}