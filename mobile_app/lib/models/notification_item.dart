class AppNotificationItem {
  final String id;
  final String title;
  final String body;
  final String district;
  final String type; // alert | activity | news
  final DateTime timestamp;
  bool isRead;

  AppNotificationItem({
    required this.id,
    required this.title,
    required this.body,
    required this.district,
    required this.type,
    required this.timestamp,
    this.isRead = false,
  });
}