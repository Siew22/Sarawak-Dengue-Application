double _toDouble(dynamic val, [double fallback = 0.0]) {
  if (val == null) return fallback;
  if (val is num) return val.toDouble();
  return double.tryParse(val.toString()) ?? fallback;
}

int _toInt(dynamic val, [int fallback = 0]) {
  if (val == null) return fallback;
  if (val is num) return val.toInt();
  return int.tryParse(val.toString()) ?? fallback;
}

int? _toNullableInt(dynamic val) {
  if (val == null) return null;
  if (val is num) return val.toInt();
  return int.tryParse(val.toString());
}

class UserProfile {
  final int id;
  final String username;
  final String email;
  final String registeredDistrict;
  final String role;
  final String subscriptionTier;
  final String? avatarUrl;

  UserProfile({
    required this.id,
    required this.username,
    required this.email,
    required this.registeredDistrict,
    required this.role,
    this.subscriptionTier = 'free',
    this.avatarUrl,
  });

  bool get isAdmin => role == 'admin';
  bool get isPro => subscriptionTier == 'pro' || isAdmin;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: _toInt(json['id']),
      username: json['username']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      registeredDistrict: json['registered_district']?.toString() ?? 'Kuching',
      role: json['role']?.toString() ?? 'user',
      subscriptionTier: json['subscription_tier']?.toString() ?? 'free',
      avatarUrl: json['avatar_url']?.toString(),
    );
  }
}

class DistrictRisk {
  final String district;
  final double centerLat;
  final double centerLon;
  final int histOutbreakRecords;
  final double histAvgDurationDays;
  final int activeReports;
  final double mlBaselineScore;
  final int riskScore;
  final String riskLevel;
  final String rlPolicyUsed;

  DistrictRisk({
    required this.district,
    required this.centerLat,
    required this.centerLon,
    required this.histOutbreakRecords,
    required this.histAvgDurationDays,
    required this.activeReports,
    required this.mlBaselineScore,
    required this.riskScore,
    required this.riskLevel,
    this.rlPolicyUsed = 'BALANCED',
  });

  factory DistrictRisk.fromJson(Map<String, dynamic> json) {
    return DistrictRisk(
      district: json['district']?.toString() ?? '',
      centerLat: _toDouble(json['center_lat'], 1.55),
      centerLon: _toDouble(json['center_lon'], 110.36),
      histOutbreakRecords: _toInt(json['hist_outbreak_records']),
      histAvgDurationDays: _toDouble(json['hist_avg_duration_days']),
      activeReports: _toInt(json['active_reports']),
      mlBaselineScore: _toDouble(json['ml_baseline_score']),
      riskScore: _toInt(json['risk_score']),
      riskLevel: json['risk_level']?.toString() ?? 'Low',
      rlPolicyUsed: json['rl_policy_used']?.toString() ?? 'BALANCED',
    );
  }
}

class AnonymizedPin {
  final int id;
  final String district;
  final String title;
  final double publicLatitude;
  final double publicLongitude;
  final String status;
  final bool isLocked;
  final String createdAt;

  AnonymizedPin({
    required this.id,
    required this.district,
    required this.title,
    required this.publicLatitude,
    required this.publicLongitude,
    required this.status,
    required this.isLocked,
    required this.createdAt,
  });

  factory AnonymizedPin.fromJson(Map<String, dynamic> json) {
    return AnonymizedPin(
      id: _toInt(json['id']),
      district: json['district']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      publicLatitude: _toDouble(json['public_latitude'], 1.55),
      publicLongitude: _toDouble(json['public_longitude'], 110.36),
      status: json['status']?.toString() ?? 'active',
      isLocked: json['is_locked'] == true || json['is_locked'] == 1,
      createdAt: json['created_at']?.toString() ?? '',
    );
  }
}

class FacilityItem {
  final int id;
  final String facilityName;
  final String facilityType;
  final String district;
  final double latitude;
  final double longitude;
  final String? address;
  final String? phone;

  FacilityItem({
    required this.id,
    required this.facilityName,
    required this.facilityType,
    required this.district,
    required this.latitude,
    required this.longitude,
    this.address,
    this.phone,
  });

  factory FacilityItem.fromJson(Map<String, dynamic> json) {
    return FacilityItem(
      id: _toInt(json['id']),
      facilityName: json['facility_name']?.toString() ?? '',
      facilityType: json['facility_type']?.toString() ?? '',
      district: json['district']?.toString() ?? '',
      latitude: _toDouble(json['latitude'], 1.55),
      longitude: _toDouble(json['longitude'], 110.36),
      address: json['address']?.toString(),
      phone: json['phone']?.toString(),
    );
  }
}

class HazardReport {
  final int id;
  final String authorDisplay;
  final String district;
  final String title;
  final String description;
  final double publicLatitude;
  final double publicLongitude;
  final bool hasPhoto;
  final String? photoUrl;
  final String photoNotice;
  final String status;
  final bool isLocked;
  final int commentCount;
  final int maxComments;
  final String createdAt;

  HazardReport({
    required this.id,
    required this.authorDisplay,
    required this.district,
    required this.title,
    required this.description,
    required this.publicLatitude,
    required this.publicLongitude,
    required this.hasPhoto,
    this.photoUrl,
    required this.photoNotice,
    required this.status,
    required this.isLocked,
    required this.commentCount,
    required this.maxComments,
    required this.createdAt,
  });

  factory HazardReport.fromJson(Map<String, dynamic> json) {
    return HazardReport(
      id: _toInt(json['id']),
      authorDisplay: json['author_display']?.toString() ?? 'Anonymous',
      district: json['district']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      publicLatitude: _toDouble(json['public_latitude'], 1.55),
      publicLongitude: _toDouble(json['public_longitude'], 110.36),
      hasPhoto: json['has_photo'] == true,
      photoUrl: json['photo_url']?.toString(),
      photoNotice: json['photo_notice']?.toString() ?? '',
      status: json['status']?.toString() ?? 'active',
      isLocked: json['is_locked'] == true || json['is_locked'] == 1,
      commentCount: _toInt(json['comment_count']),
      maxComments: _toInt(json['max_comments'], 5),
      createdAt: json['created_at']?.toString() ?? '',
    );
  }
}

class ReportComment {
  final int id;
  final String authorDisplay;
  final String commentText;
  final String createdAt;

  ReportComment({
    required this.id,
    required this.authorDisplay,
    required this.commentText,
    required this.createdAt,
  });

  factory ReportComment.fromJson(Map<String, dynamic> json) {
    return ReportComment(
      id: _toInt(json['id']),
      authorDisplay: json['author_display']?.toString() ?? 'Anonymous',
      commentText: json['comment_text']?.toString() ?? '',
      createdAt: json['created_at']?.toString() ?? '',
    );
  }
}

class DengueResource {
  final int id;
  final String title;
  final String region;
  final String summaryText;
  final int? dailyCasesRef;
  final int? cumulativeCasesRef;
  final String officialUrl;
  final String sourceName;
  final String reportingPeriod;
  final String dataType;
  final String verifiedDate;
  final String disclaimer;

  DengueResource({
    required this.id,
    required this.title,
    required this.region,
    required this.summaryText,
    this.dailyCasesRef,
    this.cumulativeCasesRef,
    required this.officialUrl,
    required this.sourceName,
    required this.reportingPeriod,
    required this.dataType,
    required this.verifiedDate,
    required this.disclaimer,
  });

  factory DengueResource.fromJson(Map<String, dynamic> json) {
    return DengueResource(
      id: _toInt(json['id']),
      title: json['title']?.toString() ?? '',
      region: json['region']?.toString() ?? '',
      summaryText: json['summary_text']?.toString() ?? '',
      dailyCasesRef: _toNullableInt(json['daily_cases_ref']),
      cumulativeCasesRef: _toNullableInt(json['cumulative_cases_ref']),
      officialUrl: json['official_url']?.toString() ?? '',
      sourceName: json['source_name']?.toString() ?? '',
      reportingPeriod: json['reporting_period']?.toString() ?? '',
      dataType: json['data_type']?.toString() ?? '',
      verifiedDate: json['verified_date']?.toString() ?? '',
      disclaimer: json['disclaimer']?.toString() ?? '',
    );
  }
}

class PreventionGuideline {
  final int id;
  final String category;
  final String title;
  final String content;
  final String sourceName;
  final String sourceUrl;
  final String verifiedDate;

  PreventionGuideline({
    required this.id,
    required this.category,
    required this.title,
    required this.content,
    required this.sourceName,
    required this.sourceUrl,
    required this.verifiedDate,
  });

  factory PreventionGuideline.fromJson(Map<String, dynamic> json) {
    return PreventionGuideline(
      id: _toInt(json['id']),
      category: json['category']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
      sourceName: json['source_name']?.toString() ?? '',
      sourceUrl: json['source_url']?.toString() ?? '',
      verifiedDate: json['verified_date']?.toString() ?? '',
    );
  }
}

class NewsItem {
  final int id;
  final String title;
  final String summary;
  final String district;
  final String severity;
  final String sourceName;
  final String sourceUrl;
  final String? imageUrl;
  final String publishedDate;

  NewsItem({
    required this.id,
    required this.title,
    required this.summary,
    required this.district,
    required this.severity,
    required this.sourceName,
    required this.sourceUrl,
    this.imageUrl,
    required this.publishedDate,
  });

  factory NewsItem.fromJson(Map<String, dynamic> json) {
    return NewsItem(
      id: _toInt(json['id']),
      title: json['title']?.toString() ?? '',
      summary: json['summary']?.toString() ?? '',
      district: json['district']?.toString() ?? 'Sarawak',
      severity: json['severity']?.toString() ?? 'info',
      sourceName: json['source_name']?.toString() ?? '',
      sourceUrl: json['source_url']?.toString() ?? '',
      imageUrl: json['image_url']?.toString(),
      publishedDate: json['published_date']?.toString() ?? '',
    );
  }
}

class RegionAlert {
  final String checkedDistrict;
  final String locationSource;
  final int riskScore;
  final String riskLevel;
  final int activeReports;
  final int? latestTaskId;
  final bool shouldNotifyWarning;
  final String warningTitle;
  final String warningMessage;
  final List<NewsItem> newsAlerts;

  RegionAlert({
    required this.checkedDistrict,
    required this.locationSource,
    required this.riskScore,
    required this.riskLevel,
    required this.activeReports,
    this.latestTaskId,
    required this.shouldNotifyWarning,
    required this.warningTitle,
    required this.warningMessage,
    required this.newsAlerts,
  });

  factory RegionAlert.fromJson(Map<String, dynamic> json) {
    final list = (json['news_alerts'] as List<dynamic>? ?? [])
        .map((e) => NewsItem.fromJson(e as Map<String, dynamic>))
        .toList();
    return RegionAlert(
      checkedDistrict: json['checked_district']?.toString() ?? '',
      locationSource: json['location_source']?.toString() ?? '',
      riskScore: _toInt(json['risk_score']),
      riskLevel: json['risk_level']?.toString() ?? 'Low',
      activeReports: _toInt(json['active_reports']),
      latestTaskId: _toNullableInt(json['latest_task_id']),
      shouldNotifyWarning: json['should_notify_warning'] == true,
      warningTitle: json['warning_title']?.toString() ?? '',
      warningMessage: json['warning_message']?.toString() ?? '',
      newsAlerts: list,
    );
  }
}

class AdminReportItem {
  final int id;
  final String district;
  final String title;
  final String description;
  final String reporterUsername;
  final String reporterEmail;
  final bool reporterIsBanned;
  final double exactLatitude;
  final double exactLongitude;
  final String? photoUrl;
  final String status;
  final int pendingFlags;
  final String createdAt;

  AdminReportItem({
    required this.id,
    required this.district,
    required this.title,
    required this.description,
    required this.reporterUsername,
    required this.reporterEmail,
    required this.reporterIsBanned,
    required this.exactLatitude,
    required this.exactLongitude,
    this.photoUrl,
    required this.status,
    required this.pendingFlags,
    required this.createdAt,
  });

  factory AdminReportItem.fromJson(Map<String, dynamic> json) {
    return AdminReportItem(
      id: _toInt(json['id']),
      district: json['district']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      reporterUsername: json['reporter_username']?.toString() ?? '',
      reporterEmail: json['reporter_email']?.toString() ?? '',
      reporterIsBanned:
          json['reporter_is_banned'] == 1 || json['reporter_is_banned'] == true,
      exactLatitude: _toDouble(json['exact_latitude']),
      exactLongitude: _toDouble(json['exact_longitude']),
      photoUrl: json['photo_url']?.toString(),
      status: json['status']?.toString() ?? 'active',
      pendingFlags: _toInt(json['pending_flags']),
      createdAt: json['created_at']?.toString() ?? '',
    );
  }
}

class AbuseFlagItem {
  final int flagId;
  final String reason;
  final String flagStatus;
  final String flaggedAt;
  final int reportId;
  final String district;
  final String reportTitle;
  final String reportStatus;
  final String reportAuthorUsername;
  final String flaggedByUsername;

  AbuseFlagItem({
    required this.flagId,
    required this.reason,
    required this.flagStatus,
    required this.flaggedAt,
    required this.reportId,
    required this.district,
    required this.reportTitle,
    required this.reportStatus,
    required this.reportAuthorUsername,
    required this.flaggedByUsername,
  });

  factory AbuseFlagItem.fromJson(Map<String, dynamic> json) {
    return AbuseFlagItem(
      flagId: _toInt(json['flag_id']),
      reason: json['reason']?.toString() ?? '',
      flagStatus: json['flag_status']?.toString() ?? '',
      flaggedAt: json['flagged_at']?.toString() ?? '',
      reportId: _toInt(json['report_id']),
      district: json['district']?.toString() ?? '',
      reportTitle: json['report_title']?.toString() ?? '',
      reportStatus: json['report_status']?.toString() ?? '',
      reportAuthorUsername: json['report_author_username']?.toString() ?? '',
      flaggedByUsername: json['flagged_by_username']?.toString() ?? '',
    );
  }
}

class ManagedUserItem {
  final int id;
  final String username;
  final String email;
  final String registeredDistrict;
  final String role;
  final bool isBanned;

  ManagedUserItem({
    required this.id,
    required this.username,
    required this.email,
    required this.registeredDistrict,
    required this.role,
    required this.isBanned,
  });

  factory ManagedUserItem.fromJson(Map<String, dynamic> json) {
    return ManagedUserItem(
      id: _toInt(json['id']),
      username: json['username']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      registeredDistrict: json['registered_district']?.toString() ?? '',
      role: json['role']?.toString() ?? 'user',
      isBanned: json['is_banned'] == 1 || json['is_banned'] == true,
    );
  }
}

class CommunityTaskItem {
  final int id;
  final String title;
  final String targetDistrict;
  final String description;
  final String priority;
  final String status;
  final bool isAssignedToMe;
  final bool isClaimedByMe;
  final bool canClaim;
  final String claimedDisplay;
  final String? completionNotes;
  final bool hasCompletionPhoto;
  final String? bannerUrl;
  final String? pdfUrl;
  final String? scheduledAt;
  final String? submittedAt;
  final String? approvedAt;
  final String? createdAt;
  final int yesCount;
  final int noCount;
  final String? myResponse;

  CommunityTaskItem({
    required this.id,
    required this.title,
    required this.targetDistrict,
    required this.description,
    required this.priority,
    required this.status,
    required this.isAssignedToMe,
    required this.isClaimedByMe,
    required this.canClaim,
    required this.claimedDisplay,
    this.completionNotes,
    required this.hasCompletionPhoto,
    this.bannerUrl,
    this.pdfUrl,
    this.scheduledAt,
    this.submittedAt,
    this.approvedAt,
    this.createdAt,
    this.yesCount = 0,
    this.noCount = 0,
    this.myResponse,
  });

  factory CommunityTaskItem.fromJson(Map<String, dynamic> json) {
    return CommunityTaskItem(
      id: _toInt(json['id']),
      title: json['title']?.toString() ?? '',
      targetDistrict: json['target_district']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      priority: json['priority']?.toString() ?? 'normal',
      status: json['status']?.toString() ?? 'open',
      isAssignedToMe: json['is_assigned_to_me'] == true,
      isClaimedByMe: json['is_claimed_by_me'] == true,
      canClaim: json['can_claim'] == true,
      claimedDisplay: json['claimed_display']?.toString() ?? '',
      completionNotes: json['completion_notes']?.toString(),
      hasCompletionPhoto: json['has_completion_photo'] == true,
      bannerUrl: json['banner_url']?.toString(),
      pdfUrl: json['pdf_url']?.toString(),
      scheduledAt: json['scheduled_at']?.toString(),
      submittedAt: json['submitted_at']?.toString(),
      approvedAt: json['approved_at']?.toString(),
      createdAt: json['created_at']?.toString(),
      yesCount: _toInt(json['yes_count']),
      noCount: _toInt(json['no_count']),
      myResponse: json['my_response']?.toString(),
    );
  }
}

class AdminTaskItem {
  final int id;
  final String title;
  final String targetDistrict;
  final String description;
  final String priority;
  final String status;
  final String adminCreatorUsername;
  final String? assignedUsername;
  final String? claimedUsername;
  final String? completionNotes;
  final String? photoUrl;
  final String? bannerUrl;
  final String? pdfUrl;
  final String? scheduledAt;
  final String? submittedAt;
  final String? approvedAt;
  final String? createdAt;
  final int yesCount;
  final int noCount;
  final String joinedUsersList;

  AdminTaskItem({
    required this.id,
    required this.title,
    required this.targetDistrict,
    required this.description,
    required this.priority,
    required this.status,
    required this.adminCreatorUsername,
    this.assignedUsername,
    this.claimedUsername,
    this.completionNotes,
    this.photoUrl,
    this.bannerUrl,
    this.pdfUrl,
    this.scheduledAt,
    this.submittedAt,
    this.approvedAt,
    this.createdAt,
    this.yesCount = 0,
    this.noCount = 0,
    this.joinedUsersList = '',
  });

  factory AdminTaskItem.fromJson(Map<String, dynamic> json) {
    return AdminTaskItem(
      id: _toInt(json['id']),
      title: json['title']?.toString() ?? '',
      targetDistrict: json['target_district']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      priority: json['priority']?.toString() ?? 'normal',
      status: json['status']?.toString() ?? 'open',
      adminCreatorUsername: json['admin_creator_username']?.toString() ?? '',
      assignedUsername: json['assigned_username']?.toString(),
      claimedUsername: json['claimed_username']?.toString(),
      completionNotes: json['completion_notes']?.toString(),
      photoUrl: json['photo_url']?.toString(),
      bannerUrl: json['banner_url']?.toString(),
      pdfUrl: json['pdf_url']?.toString(),
      scheduledAt: json['scheduled_at']?.toString(),
      submittedAt: json['submitted_at']?.toString(),
      approvedAt: json['approved_at']?.toString(),
      createdAt: json['created_at']?.toString(),
      yesCount: _toInt(json['yes_count']),
      noCount: _toInt(json['no_count']),
      joinedUsersList: json['joined_users_list']?.toString() ?? '',
    );
  }
}

class RlPolicySummary {
  final String stateKey;
  final String actionName;
  final double qValue;
  final double reportWeight;

  RlPolicySummary({
    required this.stateKey,
    required this.actionName,
    required this.qValue,
    required this.reportWeight,
  });

  factory RlPolicySummary.fromJson(Map<String, dynamic> json) {
    return RlPolicySummary(
      stateKey: json['state_key']?.toString() ?? '',
      actionName: json['action_name']?.toString() ?? '',
      qValue: _toDouble(json['q_value']),
      reportWeight: _toDouble(json['report_weight'], 1.0),
    );
  }
}

class RlLogEntry {
  final int episodeNum;
  final String district;
  final String stateKey;
  final String actionName;
  final double reward;
  final double qBefore;
  final double qAfter;
  final String triggerSource;
  final String reason;

  RlLogEntry({
    required this.episodeNum,
    required this.district,
    required this.stateKey,
    required this.actionName,
    required this.reward,
    required this.qBefore,
    required this.qAfter,
    required this.triggerSource,
    required this.reason,
  });

  factory RlLogEntry.fromJson(Map<String, dynamic> json) {
    return RlLogEntry(
      episodeNum: _toInt(json['episode_num']),
      district: json['district']?.toString() ?? '',
      stateKey: json['state_key']?.toString() ?? '',
      actionName: json['action_name']?.toString() ?? '',
      reward: _toDouble(json['reward']),
      qBefore: _toDouble(json['q_before']),
      qAfter: _toDouble(json['q_after']),
      triggerSource: json['trigger_source']?.toString() ?? '',
      reason: json['reason']?.toString() ?? '',
    );
  }
}

class RlDashboardData {
  final String algorithm;
  final double alpha;
  final double gamma;
  final double epsilon;
  final int totalEpisodes;
  final double cumulativeReward;
  final int intervalDays;
  final String? lastSyncAt;
  final String? nextSyncAt;
  final int totalSyncRuns;
  final String lastSyncStatus;
  final List<RlPolicySummary> bestPolicies;
  final List<RlLogEntry> recentLogs;
  final List<NewsItem> ingestedWebNews;

  RlDashboardData({
    required this.algorithm,
    required this.alpha,
    required this.gamma,
    required this.epsilon,
    required this.totalEpisodes,
    required this.cumulativeReward,
    required this.intervalDays,
    this.lastSyncAt,
    this.nextSyncAt,
    required this.totalSyncRuns,
    required this.lastSyncStatus,
    required this.bestPolicies,
    required this.recentLogs,
    this.ingestedWebNews = const [],
  });

  factory RlDashboardData.fromJson(Map<String, dynamic> json) {
    final hp = (json['hyperparameters'] as Map<String, dynamic>? ?? {});
    final sched = (json['scheduler'] as Map<String, dynamic>? ?? {});
    final policies = (json['best_policies'] as List<dynamic>? ?? [])
        .map((e) => RlPolicySummary.fromJson(e as Map<String, dynamic>))
        .toList();
    final logs = (json['recent_logs'] as List<dynamic>? ?? [])
        .map((e) => RlLogEntry.fromJson(e as Map<String, dynamic>))
        .toList();
    final ingested = (json['ingested_web_news'] as List<dynamic>? ?? [])
        .map((e) => NewsItem.fromJson(e as Map<String, dynamic>))
        .toList();

    return RlDashboardData(
      algorithm: json['algorithm']?.toString() ?? '',
      alpha: _toDouble(hp['alpha'], 0.25),
      gamma: _toDouble(hp['gamma'], 0.85),
      epsilon: _toDouble(hp['epsilon'], 0.15),
      totalEpisodes: _toInt(json['total_episodes']),
      cumulativeReward: _toDouble(json['cumulative_reward']),
      intervalDays: _toInt(sched['interval_days'], 3),
      lastSyncAt: sched['last_sync_at']?.toString(),
      nextSyncAt: sched['next_sync_at']?.toString(),
      totalSyncRuns: _toInt(sched['total_runs']),
      lastSyncStatus: sched['last_status']?.toString() ?? '',
      bestPolicies: policies,
      recentLogs: logs,
      ingestedWebNews: ingested,
    );
  }
}

class AnalyticsSummaryData {
  final List<DistrictRisk> districtsComparison;
  final List<NewsItem> ingestedWebNews;
  final String generatedAt;
  final Map<String, dynamic> mlEvaluation;
  final Map<String, dynamic> qaEvaluation;
  final Map<String, dynamic> historicalTimeseries;
  final Map<String, dynamic> liveTimeseries;
  final RlDashboardData rlSummary;

  AnalyticsSummaryData({
    required this.districtsComparison,
    required this.ingestedWebNews,
    this.generatedAt = '',
    required this.mlEvaluation,
    this.qaEvaluation = const {},
    this.historicalTimeseries = const {},
    this.liveTimeseries = const {},
    required this.rlSummary,
  });

  factory AnalyticsSummaryData.fromJson(Map<String, dynamic> json) {
    final dists = (json['districts_comparison'] as List<dynamic>? ?? [])
        .map((e) => DistrictRisk.fromJson(e as Map<String, dynamic>))
        .toList();
    final news = (json['ingested_web_news'] as List<dynamic>? ?? [])
        .map((e) => NewsItem.fromJson(e as Map<String, dynamic>))
        .toList();
    final ml = (json['ml_evaluation'] as Map<String, dynamic>? ?? {});
    final qa = (json['qa_evaluation'] as Map<String, dynamic>? ?? {});
    final hist = (json['historical_timeseries'] as Map<String, dynamic>? ?? {});
    final live = (json['live_timeseries'] as Map<String, dynamic>? ?? {});
    final rl = RlDashboardData.fromJson(
        (json['rl_summary'] as Map<String, dynamic>? ?? {}));

    return AnalyticsSummaryData(
      districtsComparison: dists,
      ingestedWebNews: news,
      generatedAt: json['generated_at']?.toString() ?? '',
      mlEvaluation: ml,
      qaEvaluation: qa,
      historicalTimeseries: hist,
      liveTimeseries: live,
      rlSummary: rl,
    );
  }
}

class HomeKitSubscription {
  final int id;
  final String deliveryName;
  final String phoneNumber;
  final String deliveryAddress;
  final String district;
  final String status;
  final String nextDeliveryDate;
  final String itemsSummary;

  HomeKitSubscription({
    required this.id,
    required this.deliveryName,
    required this.phoneNumber,
    required this.deliveryAddress,
    required this.district,
    required this.status,
    required this.nextDeliveryDate,
    required this.itemsSummary,
  });

  factory HomeKitSubscription.fromJson(Map<String, dynamic> json) {
    return HomeKitSubscription(
      id: _toInt(json['id']),
      deliveryName: json['delivery_name']?.toString() ?? '',
      phoneNumber: json['phone_number']?.toString() ?? '',
      deliveryAddress: json['delivery_address']?.toString() ?? '',
      district: json['district']?.toString() ?? '',
      status: json['status']?.toString() ?? 'active',
      nextDeliveryDate: json['next_delivery_date']?.toString() ?? '',
      itemsSummary: json['items_summary']?.toString() ?? '',
    );
  }
}

class FinancialRoiSummary {
  final double totalArr;
  final double annualCost;
  final double netProfit;
  final double roiPct;
  final double paybackMonths;
  final int b2gCount;
  final double b2gRevenue;
  final int b2cCount;
  final double b2cRevenue;
  final double foggingSaved;
  final double hospitalSaved;
  final int preventedCases;

  FinancialRoiSummary({
    required this.totalArr,
    required this.annualCost,
    required this.netProfit,
    required this.roiPct,
    required this.paybackMonths,
    required this.b2gCount,
    required this.b2gRevenue,
    required this.b2cCount,
    required this.b2cRevenue,
    required this.foggingSaved,
    required this.hospitalSaved,
    required this.preventedCases,
  });

  factory FinancialRoiSummary.fromJson(Map<String, dynamic> json) {
    final fin = (json['financial_summary'] as Map<String, dynamic>? ?? {});
    final rev = (json['revenue_streams'] as Map<String, dynamic>? ?? {});
    final soc = (json['social_cost_avoidance'] as Map<String, dynamic>? ?? {});

    return FinancialRoiSummary(
      totalArr: _toDouble(fin['total_arr_myr']),
      annualCost: _toDouble(fin['annual_cost_myr'], 35000.0),
      netProfit: _toDouble(fin['net_profit_myr']),
      roiPct: _toDouble(fin['financial_roi_pct']),
      paybackMonths: _toDouble(fin['payback_months']),
      b2gCount: _toInt(rev['b2g_councils_count']),
      b2gRevenue: _toDouble(rev['b2g_annual_myr']),
      b2cCount: _toInt(rev['b2c_subscribers_count']),
      b2cRevenue: _toDouble(rev['b2c_annual_myr']),
      foggingSaved: _toDouble(soc['municipal_fogging_saved_myr']),
      hospitalSaved: _toDouble(soc['hospital_subsidies_saved_myr']),
      preventedCases: _toInt(soc['prevented_hospitalizations']),
    );
  }
}