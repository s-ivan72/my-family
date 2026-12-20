import 'package:material_ui/material_ui.dart';

import '../models/family_models.dart';
import '../state/family_controller.dart';

class ChatTab extends StatefulWidget {
  const ChatTab({super.key, required this.controller});

  final FamilyController controller;

  @override
  State<ChatTab> createState() => _ChatTabState();
}

class _ChatTabState extends State<ChatTab> {
  final _textController = TextEditingController();
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send(String text, {MessageKind kind = MessageKind.text}) async {
    if (text.trim().isEmpty) return;
    await widget.controller.sendChatMessage(text, kind: kind);
    if (kind == MessageKind.text) {
      _textController.clear();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final messages = widget.controller.messages;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final syncError = widget.controller.isSynced
        ? widget.controller.syncError
        : null;

    return Column(
      children: [
        if (syncError != null)
          Container(
            width: double.infinity,
            color: colors.errorContainer,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Text(
              syncError,
              style: TextStyle(color: colors.onErrorContainer),
            ),
          ),
        Expanded(
          child: messages.isEmpty
              ? const Center(child: Text('Сообщений пока нет'))
              : ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.all(12),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final msg = messages[index];
                    return _MessageBubble(message: msg);
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ActionChip(
                  avatar: const Icon(Icons.home_rounded, size: 16),
                  label: const Text('Я дома'),
                  onPressed: () => _send('Я дома', kind: MessageKind.status),
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.directions_walk_rounded, size: 16),
                  label: const Text('В пути'),
                  onPressed: () => _send('В пути', kind: MessageKind.status),
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.call_rounded, size: 16),
                  label: const Text('Позвони мне'),
                  onPressed: () =>
                      _send('Позвони мне', kind: MessageKind.status),
                ),
              ],
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
          color: colors.surfaceContainerLow,
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _textController,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (value) => _send(value),
                  decoration: InputDecoration(
                    hintText: 'Написать семье...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Отправить',
                onPressed: () => _send(_textController.text),
                icon: const Icon(Icons.send_rounded),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    Color bgColor;
    Color borderColor;
    IconData? leadingIcon;
    Color iconColor;

    switch (message.kind) {
      case MessageKind.sos:
        bgColor = Colors.red.shade50;
        borderColor = Colors.red.shade400;
        leadingIcon = Icons.warning_amber_rounded;
        iconColor = Colors.red.shade700;
      case MessageKind.geofence:
        bgColor = colors.secondaryContainer;
        borderColor = colors.secondary;
        leadingIcon = Icons.radar_rounded;
        iconColor = colors.onSecondaryContainer;
      case MessageKind.status:
        bgColor = colors.primaryContainer;
        borderColor = colors.primary;
        leadingIcon = Icons.bolt_rounded;
        iconColor = colors.onPrimaryContainer;
      case MessageKind.text:
        bgColor = colors.surfaceContainerHighest;
        borderColor = Colors.transparent;
        leadingIcon = null;
        iconColor = colors.primary;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (leadingIcon != null) ...[
                Icon(leadingIcon, size: 18, color: iconColor),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  message.senderName,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: message.kind == MessageKind.sos
                        ? Colors.red.shade800
                        : null,
                  ),
                ),
              ),
              Text(
                formatTimeHm(message.timestamp),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            message.text,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: message.kind == MessageKind.sos
                  ? FontWeight.w600
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
