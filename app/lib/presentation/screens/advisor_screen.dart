import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:giftkey/application/app_controller.dart';
import 'package:giftkey/core/giftkey_theme.dart';
import 'package:giftkey/domain/agent_models.dart';
import 'package:giftkey/presentation/widgets/common.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

class AdvisorScreen extends ConsumerStatefulWidget {
  const AdvisorScreen({super.key});

  @override
  ConsumerState<AdvisorScreen> createState() => _AdvisorScreenState();
}

class _AdvisorScreenState extends ConsumerState<AdvisorScreen> {
  final _composer = TextEditingController();
  List<AgentRecipient> _recipients = const [];
  AgentRecipient? _recipient;
  AgentSession? _session;
  List<AgentMessage> _messages = const [];
  List<MemorySuggestion> _suggestions = const [];
  List<AgentTraceEvent> _traceEvents = const [];
  List<AgentSource> _sources = const [];
  String? _progress;
  String? _error;
  bool _loading = true;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_load);
  }

  @override
  void dispose() {
    _composer.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final api = ref.read(giftKeyApiProvider);
      final recipients = await api.listRecipients();
      if (!mounted) return;
      setState(() {
        _recipients = recipients;
        _recipient = recipients.firstOrNull;
        _loading = false;
      });
      if (_recipient == null) return;
      final sessions = await api.listAgentSessions();
      final matching = sessions
          .where((item) => item.recipientId == _recipient!.id)
          .firstOrNull;
      if (matching != null) {
        final detail = await api.getAgentSession(matching.id);
        if (mounted) {
          setState(() {
            _session = detail;
            _messages = detail.messages;
          });
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.toString();
        });
      }
    }
  }

  Future<void> _createRecipient() async {
    var draftName = '';
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('\u521b\u5efa\u6536\u793c\u4eba'),
        content: TextField(
          onChanged: (value) => draftName = value,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '\u79f0\u547c\u6216\u5907\u6ce8\u540d',
          ),
          onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('\u53d6\u6d88'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, draftName.trim()),
            child: const Text('\u521b\u5efa'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    try {
      final created = await ref.read(giftKeyApiProvider).createRecipient(name);
      if (!mounted) return;
      setState(() {
        _recipients = [created, ..._recipients];
        _recipient = created;
        _session = null;
        _messages = const [];
        _traceEvents = const [];
        _error = null;
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _error =
              '\u521b\u5efa\u5931\u8d25\uff0c\u8bf7\u68c0\u67e5\u7f51\u7edc\u540e\u91cd\u8bd5',
        );
      }
    }
  }

  Future<void> _send() async {
    final recipient = _recipient;
    final text = _composer.text.trim();
    if (recipient == null || text.isEmpty || _sending) return;
    _composer.clear();
    setState(() {
      _sending = true;
      _progress = '\u6b63\u5728\u5236\u5b9a\u8ba1\u5212';
      _error = null;
      _messages = [
        ..._messages,
        AgentMessage(id: '', role: 'user', content: text),
      ];
      _traceEvents = const [];
    });
    try {
      final api = ref.read(giftKeyApiProvider);
      final session =
          _session ?? await api.createAgentSession(recipient.id, title: text);
      final answer = await api.sendAgentMessage(
        session.id,
        text,
        onProgress: (label) {
          if (mounted) setState(() => _progress = label);
        },
        onTrace: (event) {
          if (!mounted) return;
          setState(() {
            _traceEvents = [..._traceEvents, event];
          });
        },
      );
      AgentSession? detail;
      try {
        detail = await api.getAgentSession(session.id);
      } catch (_) {
        detail = null;
      }
      if (!mounted) return;
      setState(() {
        _session = detail ?? session;
        _messages =
            detail?.messages ??
            [
              ..._messages,
              AgentMessage(id: '', role: 'assistant', content: answer.message),
            ];
        _suggestions = answer.memorySuggestions;
        _sources = answer.sources;
        _traceEvents = answer.traceEvents;
        _sending = false;
        _progress = null;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _sending = false;
          _progress = null;
          _error = error.toString();
        });
      }
    }
  }

  Future<void> _remember(MemorySuggestion suggestion) async {
    final recipient = _recipient;
    if (recipient == null) return;
    try {
      await ref
          .read(giftKeyApiProvider)
          .confirmMemory(recipient.id, suggestion);
      if (!mounted) return;
      setState(
        () => _suggestions = _suggestions
            .where((item) => item != suggestion)
            .toList(),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('\u5df2\u8bb0\u4f4f\u8fd9\u6761\u504f\u597d'),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      PageHeader(
        title: '\u793c\u7269\u987e\u95ee',
        trailing: IconButton(
          tooltip: '\u521b\u5efa\u6536\u793c\u4eba',
          onPressed: _createRecipient,
          icon: const Icon(LucideIcons.userPlus, size: 20),
        ),
      ),
      if (_loading)
        const Expanded(child: Center(child: CircularProgressIndicator()))
      else if (_recipients.isEmpty)
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  LucideIcons.contactRound,
                  size: 42,
                  color: GiftKeyColors.sage,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _createRecipient,
                  icon: const Icon(LucideIcons.userPlus, size: 18),
                  label: const Text('\u521b\u5efa\u6536\u793c\u4eba'),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        )
      else
        Expanded(child: _conversation(context)),
    ],
  );

  Widget _conversation(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
        child: DropdownButtonFormField<String>(
          initialValue: _recipient?.id,
          decoration: const InputDecoration(
            prefixIcon: Icon(LucideIcons.userRound, size: 18),
            labelText: '\u6536\u793c\u4eba',
          ),
          items: _recipients
              .map(
                (item) => DropdownMenuItem(
                  value: item.id,
                  child: Text(item.displayName),
                ),
              )
              .toList(),
          onChanged: (id) {
            setState(() {
              _recipient = _recipients
                  .where((item) => item.id == id)
                  .firstOrNull;
              _session = null;
              _messages = const [];
              _suggestions = const [];
              _sources = const [];
            });
            _traceEvents = const [];
          },
        ),
      ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_messages.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 56),
                child: Center(
                  child: Text(
                    '\u8bf4\u8bf4\u9001\u793c\u573a\u666f\u548c TA \u7684\u504f\u597d',
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: Colors.black54),
                  ),
                ),
              ),
            for (final message in _messages) _MessageBubble(message: message),
            if (_progress != null) _ProgressBand(label: _progress!),
            if (_traceEvents.isNotEmpty) _AgentTracePanel(events: _traceEvents),
            for (final suggestion in _suggestions)
              _MemoryCandidate(
                suggestion: suggestion,
                onRemember: () => _remember(suggestion),
                onDismiss: () => setState(
                  () => _suggestions = _suggestions
                      .where((item) => item != suggestion)
                      .toList(),
                ),
              ),
            for (final source in _sources)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    side: const BorderSide(color: Colors.black12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    dense: true,
                    leading: const Icon(LucideIcons.shoppingBag, size: 18),
                    title: Text(
                      source.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      source.url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      tooltip: '\u590d\u5236\u94fe\u63a5',
                      icon: const Icon(LucideIcons.copy, size: 17),
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: source.url),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                '\u5df2\u590d\u5236\u5546\u54c1\u94fe\u63a5',
                              ),
                            ),
                          );
                        }
                      },
                    ),
                    onTap: () => _openUrl(context, source.url),
                  ),
                ),
              ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _composer,
                  minLines: 1,
                  maxLines: 4,
                  enabled: !_sending,
                  decoration: const InputDecoration(
                    hintText: '\u7ee7\u7eed\u95ee\u793c\u7269\u987e\u95ee',
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: '\u53d1\u9001',
                onPressed: _sending ? null : _send,
                icon: _sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.send, size: 19),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class _AgentTracePanel extends StatelessWidget {
  const _AgentTracePanel({required this.events});

  final List<AgentTraceEvent> events;

  @override
  Widget build(BuildContext context) {
    final visible = events
        .where(
          (event) =>
              event.type == 'plan_created' ||
              event.type == 'model_turn_completed' ||
              event.type == 'tool_started' ||
              event.type == 'tool_completed' ||
              event.type == 'run_replanned' ||
              event.type == 'run_completed' ||
              event.type == 'run_failed',
        )
        .toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: GiftKeyColors.ink.withValues(alpha: 0.04),
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: Colors.black12),
          borderRadius: BorderRadius.circular(8),
        ),
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          initiallyExpanded: events.lastOrNull?.type != 'run_completed',
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          leading: const Icon(
            LucideIcons.listTree,
            size: 18,
            color: GiftKeyColors.sage,
          ),
          title: const Text(
            '\u6267\u884c\u8bb0\u5f55',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            '\u5df2\u8bb0\u5f55 ${visible.length} \u4e2a\u5173\u952e\u6b65\u9aa4',
          ),
          children: [
            for (final event in visible)
              Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      _traceIcon(event),
                      size: 16,
                      color: _traceColor(event),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            event.label,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (_traceDetails(event) case final details?)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                details,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: Colors.black54,
                                      height: 1.35,
                                    ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (event.data['durationMs'] is num)
                      Text(
                        '${event.data['durationMs']} ms',
                        style: Theme.of(
                          context,
                        ).textTheme.labelSmall?.copyWith(color: Colors.black45),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String? _traceDetails(AgentTraceEvent event) {
    if (event.type == 'plan_created') {
      final steps = event.data['steps'] as List<dynamic>? ?? const [];
      final titles = steps
          .map((step) => step is Map ? step['title']?.toString() : null)
          .whereType<String>()
          .where((title) => title.isNotEmpty)
          .toList();
      return titles.isEmpty ? null : titles.join('  ->  ');
    }
    if (event.type == 'tool_started') {
      final arguments = event.data['arguments'];
      if (arguments is Map && arguments.isNotEmpty) {
        return '\u53c2\u6570\uff1a${_formatTraceMap(arguments)}';
      }
    }
    if (event.type == 'tool_completed') {
      final result = event.data['result'];
      if (result is Map) {
        final parts = <String>[];
        final count = result['resultCount'];
        final priced = result['pricedResults'];
        final sources = result['sources'];
        if (count is num) parts.add('\u8fd4\u56de ${count.toInt()} \u6761');
        if (priced is num) {
          parts.add('\u542b\u4ef7\u683c ${priced.toInt()} \u6761');
        }
        if (sources is List && sources.isNotEmpty) {
          parts.add('\u6765\u6e90\uff1a${sources.take(4).join('\u3001')}');
        }
        if (parts.isNotEmpty) return parts.join(' \u00b7 ');
        if (result['error'] case final error?) {
          return '\u9519\u8bef\uff1a$error';
        }
      }
    }
    if (event.type == 'run_completed') {
      final calls = event.data['toolCalls'];
      final domains = event.data['sourceDomains'];
      final parts = <String>[];
      if (calls is num) {
        parts.add('\u5de5\u5177\u8c03\u7528 ${calls.toInt()} \u6b21');
      }
      if (domains is List && domains.isNotEmpty) {
        parts.add('\u94fe\u63a5\u6765\u6e90\uff1a${domains.take(4).join('\u3001')}');
      }
      return parts.isEmpty ? null : parts.join(' \u00b7 ');
    }
    return null;
  }

  static String _formatTraceMap(Map<dynamic, dynamic> values) => values.entries
      .take(6)
      .map((entry) => '${entry.key}=${entry.value}')
      .join(' \u00b7 ');

  static IconData _traceIcon(AgentTraceEvent event) => switch (event.type) {
    'plan_created' => LucideIcons.route,
    'tool_started' || 'tool_completed' => LucideIcons.wrench,
    'run_completed' => LucideIcons.circleCheck,
    'run_failed' => LucideIcons.circleAlert,
    _ => LucideIcons.brainCircuit,
  };

  static Color _traceColor(AgentTraceEvent event) => switch (event.type) {
    'run_failed' => Colors.red.shade700,
    'run_completed' => GiftKeyColors.sage,
    'tool_started' || 'tool_completed' => GiftKeyColors.coral,
    _ => GiftKeyColors.ink,
  };
}

Future<void> _openUrl(BuildContext context, String? value) async {
  final uri = Uri.tryParse(value ?? '');
  if (uri == null ||
      !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('\u65e0\u6cd5\u6253\u5f00\u8be5\u94fe\u63a5'),
        ),
      );
    }
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final AgentMessage message;

  @override
  Widget build(BuildContext context) {
    final user = message.role == 'user';
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 340),
        margin: const EdgeInsets.only(bottom: 9),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        decoration: BoxDecoration(
          color: user ? GiftKeyColors.ink : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: user ? null : Border.all(color: Colors.black12),
        ),
        child: user
            ? Text(message.content, style: const TextStyle(color: Colors.white))
            : MarkdownBody(
                data: message.content,
                selectable: true,
                styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context))
                    .copyWith(
                      p: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: GiftKeyColors.ink,
                        height: 1.55,
                      ),
                      h1: Theme.of(context).textTheme.titleLarge,
                      h2: Theme.of(context).textTheme.titleMedium,
                      h3: Theme.of(context).textTheme.titleSmall,
                      blockquoteDecoration: const BoxDecoration(
                        border: Border(
                          left: BorderSide(color: GiftKeyColors.sage, width: 3),
                        ),
                      ),
                    ),
                onTapLink: (_, href, _) => _openUrl(context, href),
              ),
      ),
    );
  }
}

class _ProgressBand extends StatelessWidget {
  const _ProgressBand({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(vertical: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: GiftKeyColors.ink,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      children: [
        const SizedBox(
          width: 17,
          height: 17,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: GiftKeyColors.coral,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class _MemoryCandidate extends StatelessWidget {
  const _MemoryCandidate({
    required this.suggestion,
    required this.onRemember,
    required this.onDismiss,
  });
  final MemorySuggestion suggestion;
  final VoidCallback onRemember;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(top: 8),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(LucideIcons.brain, size: 17, color: GiftKeyColors.sage),
              SizedBox(width: 7),
              Text(
                '\u5efa\u8bae\u8bb0\u4f4f',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(suggestion.content),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: onDismiss,
                child: const Text('\u5ffd\u7565'),
              ),
              FilledButton.icon(
                onPressed: onRemember,
                icon: const Icon(LucideIcons.check, size: 16),
                label: const Text('\u8bb0\u4f4f'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
