import 'package:flutter/material.dart';
import '../services/api_service.dart';
import 'payment_screen.dart';

class _ChatMessage {
  final bool isUser;
  final String text;
  final String? source;

  _ChatMessage({required this.isUser, required this.text, this.source});
}

class AiAdvisorScreen extends StatefulWidget {
  const AiAdvisorScreen({super.key});

  @override
  State<AiAdvisorScreen> createState() => _AiAdvisorScreenState();
}

class _AiAdvisorScreenState extends State<AiAdvisorScreen> {
  final _ctrl = TextEditingController();
  final List<_ChatMessage> _messages = [];
  bool _isPro = false;
  int _remainingFree = 2;
  bool _sending = false;

  static const _quickPrompts = [
    'How risky is my district today?',
    'Which Sarawak district has the highest risk?',
    'Nearest MOH clinics in Kuching?',
    'What are dengue warning signs?',
    'Latest dengue news & tasks in Sibu?',
  ];

  @override
  void initState() {
    super.initState();
    _loadQuota();
    _messages.add(_ChatMessage(
      isUser: false,
      text: 'Hello! I am powered 100% by our own trained ML models (TF-IDF + LogisticRegression Intent Classifier + GradientBoosting Risk Model + Q-Learning RL).\n'
          'I answer questions directly using our trained GradientBoosting ML model (80.93% accuracy), Q-Learning RL weights, live MySQL hazard reports, and 560 MOH clinics.',
      source: 'Trained ML + RL + Live MySQL',
    ));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _loadQuota() async {
    try {
      final q = await ApiService.instance.fetchAiQuota();
      if (!mounted) return;
      setState(() {
        _isPro = q['is_pro'] == true;
        _remainingFree = (q['remaining_free'] as num?)?.toInt() ?? 0;
      });
    } catch (_) {}
  }

  Future<void> _sendQuestion(String text) async {
    final q = text.trim();
    if (q.length < 2 || _sending) return;
    _ctrl.clear();
    setState(() {
      _messages.add(_ChatMessage(isUser: true, text: q));
      _sending = true;
    });

    try {
      final res = await ApiService.instance.askAiAdvisor(q);
      if (!mounted) return;
      setState(() {
        _isPro = res['is_pro'] == true;
        _remainingFree = (res['remaining_free'] as num?)?.toInt() ?? 0;
        _messages.add(_ChatMessage(
          isUser: false,
          text: res['answer']?.toString() ?? '',
          source: res['model_source']?.toString(),
        ));
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      setState(() {
        _messages.add(_ChatMessage(isUser: false, text: msg));
      });
      if (msg.toLowerCase().contains('quota') || msg.toLowerCase().contains('guard pro')) {
        _showUpgradeDialog();
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _showUpgradeDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.auto_awesome, color: Colors.amber, size: 40),
        title: const Text('Unlock Sarawak Dengue Guard Pro'),
        content: const Text(
          'Subscribe for RM 9.90 / month to unlock:\n'
          '• Unlimited AI Risk & Clinic Q&A powered by our ML + RL engine\n'
          '• Priority district outbreak & monsoon briefings\n'
          '• 20% discount on Home Care Kit deliveries\n\n'
          '(Core map, reporting, and safety info always remain 100% free.)',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Maybe Later'),
          ),
          FilledButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const PaymentScreen(autoOpenProCheckout: true),
                ),
              );
              await _loadQuota();
            },
            icon: const Icon(Icons.payment_rounded),
            label: const Text('Checkout (RM 9.90/mo)'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dengue Guard AI Advisor'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: ActionChip(
              avatar: Icon(
                _isPro ? Icons.workspace_premium : Icons.lock_open,
                size: 16,
                color: _isPro ? Colors.amber.shade800 : Colors.teal,
              ),
              label: Text(
                _isPro ? 'PRO UNLIMITED' : 'FREE ($_remainingFree left)',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
              ),
              onPressed: _isPro ? null : _showUpgradeDialog,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              children: _quickPrompts
                  .map((p) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          label: Text(p, style: const TextStyle(fontSize: 11)),
                          onPressed: () => _sendQuestion(p),
                        ),
                      ))
                  .toList(),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: _messages.length,
              itemBuilder: (_, idx) {
                final m = _messages[idx];
                return Align(
                  alignment: m.isUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.84),
                    decoration: BoxDecoration(
                      color: m.isUser
                          ? Colors.teal.shade700
                          : Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.text,
                          style: TextStyle(
                            color: m.isUser ? Colors.white : null,
                            fontSize: 13,
                          ),
                        ),
                        if (m.source != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Engine: ${m.source}',
                            style: TextStyle(
                              fontSize: 10,
                              color: m.isUser ? Colors.white70 : Colors.teal,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    decoration: const InputDecoration(
                      hintText: 'Ask about Sarawak risk, clinics, symptoms...',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: _sendQuestion,
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _sending ? null : () => _sendQuestion(_ctrl.text),
                  child: _sending
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}