import 'package:material_ui/material_ui.dart';

import '../models/family_models.dart';
import '../services/voice_service.dart';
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
  final _recorder = VoiceRecorder();
  bool _holdMode = false;
  bool _hasText = false;
  bool _cancelHint = false;

  @override
  void initState() {
    super.initState();
    _textController.addListener(() {
      final has = _textController.text.trim().isNotEmpty;
      if (has != _hasText) setState(() => _hasText = has);
    });
    _recorder.addListener(() {
      if (mounted) setState(() {});
    });
    _recorder.onLimit = (path, ms) => _sendRecording(path, ms);
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _startRecording({required bool hold}) async {
    if (!widget.controller.isSynced) {
      _toast(
        'Голосовые сообщения работают в семье на сервере (не в демо-семье).',
      );
      return;
    }
    _holdMode = hold;
    _cancelHint = false;
    final err = await _recorder.start();
    if (err != null) _toast(err);
  }

  Future<void> _sendRecording(String path, int ms) async {
    final err = await widget.controller.sendVoiceMessage(path, ms);
    if (err != null) _toast(err);
    _scrollDown();
  }

  Future<void> _finishRecording({required bool cancel}) async {
    if (!_recorder.recording) return;
    if (cancel) {
      await _recorder.cancel();
      return;
    }
    final r = await _recorder.stop();
    if (r != null) await _sendRecording(r.path, r.durationMs);
  }

  void _scrollDown() {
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
  void dispose() {
    _recorder.dispose();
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
                    return _MessageBubble(
                      message: msg,
                      controller: widget.controller,
                    );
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
        if (_recorder.recording)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            color: colors.surfaceContainerLow,
            child: Row(
              children: [
                Icon(Icons.fiber_manual_record, color: Colors.red.shade700),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _holdMode
                        ? (_cancelHint
                              ? 'Отпустите, чтобы отменить'
                              : 'Запись ${_fmt(_recorder.elapsed)}  ← сдвиньте влево для отмены')
                        : 'Запись ${_fmt(_recorder.elapsed)}',
                  ),
                ),
                if (!_holdMode) ...[
                  TextButton(
                    key: const Key('voice_cancel'),
                    onPressed: () => _finishRecording(cancel: true),
                    child: const Text('Отмена'),
                  ),
                  IconButton.filled(
                    key: const Key('voice_send'),
                    tooltip: 'Отправить',
                    onPressed: () => _finishRecording(cancel: false),
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ],
            ),
          )
        else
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
                if (_hasText)
                  IconButton.filled(
                    tooltip: 'Отправить',
                    onPressed: () => _send(_textController.text),
                    icon: const Icon(Icons.send_rounded),
                  )
                else
                  GestureDetector(
                    key: const Key('voice_record'),
                    onTap: () => _startRecording(hold: false),
                    onLongPressStart: (_) => _startRecording(hold: true),
                    onLongPressMoveUpdate: (d) {
                      final c = d.offsetFromOrigin.dx < -80;
                      if (c != _cancelHint) setState(() => _cancelHint = c);
                    },
                    onLongPressEnd: (_) {
                      if (_holdMode) _finishRecording(cancel: _cancelHint);
                    },
                    child: Tooltip(
                      message: 'Голосовое сообщение: нажмите или удерживайте',
                      child: CircleAvatar(
                        radius: 24,
                        backgroundColor: colors.primary,
                        child: Icon(Icons.mic_rounded, color: colors.onPrimary),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

String _fmt(Duration d) {
  final m = d.inMinutes;
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

class _VoiceBody extends StatelessWidget {
  const _VoiceBody({required this.message, required this.controller});

  final ChatMessage message;
  final FamilyController controller;

  @override
  Widget build(BuildContext context) {
    final total = Duration(milliseconds: int.tryParse(message.text) ?? 0);
    final pb = controller.voicePlayback;
    return AnimatedBuilder(
      animation: pb,
      builder: (context, _) {
        final playing = pb.playingId == message.id;
        final loading = pb.loadingId == message.id;
        final pos = playing ? pb.position : Duration.zero;
        final progress = total.inMilliseconds == 0
            ? 0.0
            : (pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                loading
                    ? const SizedBox(
                        width: 40,
                        height: 40,
                        child: Padding(
                          padding: EdgeInsets.all(10),
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : IconButton.filled(
                        key: Key('voice_play_${message.id}'),
                        tooltip: playing ? 'Остановить' : 'Прослушать',
                        onPressed: () => pb.toggle(
                          message.id,
                          () => controller.fetchVoiceData(message.id),
                        ),
                        icon: Icon(
                          playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                        ),
                      ),
                const SizedBox(width: 8),
                Expanded(child: LinearProgressIndicator(value: progress)),
                const SizedBox(width: 8),
                Text(playing ? '${_fmt(pos)} / ${_fmt(total)}' : _fmt(total)),
              ],
            ),
            if (controller.isPending(message.id))
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('отправляется…', style: TextStyle(fontSize: 12)),
              ),
            if (pb.error != null &&
                (playing || loading || pb.playingId == null))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  pb.error!,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message, required this.controller});

  final ChatMessage message;
  final FamilyController controller;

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
      case MessageKind.voice:
        bgColor = colors.surfaceContainerHighest;
        borderColor = colors.outlineVariant;
        leadingIcon = Icons.mic_rounded;
        iconColor = colors.primary;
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
          if (message.kind == MessageKind.voice)
            _VoiceBody(message: message, controller: controller)
          else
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
