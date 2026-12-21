import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../models/family_models.dart';
import '../services/call_service.dart';
import '../state/family_controller.dart';
import 'family_widgets.dart';

class CallScreen extends StatefulWidget {
  const CallScreen({super.key, required this.calls, this.controller});

  final CallService calls;
  final FamilyController? controller;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  Timer? _tick;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String _duration() {
    final t = widget.calls.connectedAt;
    if (t == null) return '';
    final d = DateTime.now().difference(t);
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _accept() async {
    final err = await widget.calls.accept();
    if (err != null && mounted) setState(() => _notice = err);
  }

  Future<void> _openAddParticipantSheet() async {
    final ctrl = widget.controller;
    final inCall = widget.calls.participantIds;
    final List<FamilyMember> available = ctrl == null
        ? const <FamilyMember>[]
        : callableMembers(ctrl).where((m) => !inCall.contains(m.id)).toList();

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Добавить участника в звонок',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              if (available.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'Все участники семьи уже в звонке или в семье пока нет других участников.',
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: available.length,
                    itemBuilder: (_, i) {
                      final m = available[i];
                      final initial = m.name.trim().isEmpty
                          ? '?'
                          : m.name.trim().characters.first.toUpperCase();
                      return ListTile(
                        key: Key('add_participant_${m.id}'),
                        leading: CircleAvatar(child: Text(initial)),
                        title: Text(m.name),
                        subtitle: Text(
                          widget.calls.isVideo
                              ? 'Подключится с видео'
                              : 'Подключится по голосу',
                        ),
                        trailing: const Icon(Icons.person_add_rounded),
                        onTap: () async {
                          Navigator.of(ctx).pop();
                          final messenger = ScaffoldMessenger.of(context);
                          final err = await widget.calls.addParticipant(
                            m.id,
                            m.name,
                          );
                          if (!mounted) return;
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                err ?? 'Приглашаем ${m.name}…',
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar(CallService c, String status) {
    final canAdd =
        c.phase == CallPhase.outgoing ||
        c.phase == CallPhase.connecting ||
        c.phase == CallPhase.active;
    final count = c.participants.length;
    final title = count > 1
        ? (c.isVideo
              ? 'Групповой видеозвонок ($count)'
              : 'Групповой звонок ($count)')
        : (c.isVideo ? 'Видеозвонок • Моя семья' : 'Моя семья');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                if (status.isNotEmpty)
                  Text(
                    status,
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
              ],
            ),
          ),
          if (canAdd)
            IconButton(
              key: const Key('call_add_participant'),
              tooltip: 'Добавить участника',
              style: IconButton.styleFrom(
                backgroundColor: Colors.white.withValues(alpha: 0.16),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.person_add_rounded),
              onPressed: _openAddParticipantSheet,
            ),
        ],
      ),
    );
  }

  Widget _videoTile(CallParticipant p) {
    final hasFeed = p.hasVideo && p.renderer != null;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasFeed)
            RTCVideoView(
              p.renderer!,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            )
          else
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF142459), Color(0xFF223C8E)],
                ),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 34,
                      backgroundColor: const Color(0xFFE87A5D),
                      child: Text(
                        p.name.trim().isEmpty
                            ? '?'
                            : p.name.trim().characters.first.toUpperCase(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      p.statusLabel,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Positioned(
            left: 10,
            bottom: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                p.name,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _videoBody(CallService c, String status) {
    final peers = c.participants;
    Widget remoteLayer;
    if (peers.isEmpty) {
      remoteLayer = const SizedBox.expand();
    } else if (peers.length == 1) {
      final p = peers.first;
      if (p.hasVideo && p.renderer != null) {
        remoteLayer = Stack(
          fit: StackFit.expand,
          children: [
            RTCVideoView(
              p.renderer!,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            ),
            Positioned(
              left: 16,
              bottom: 120,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  p.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        );
      } else {
        remoteLayer = Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircleAvatar(
                radius: 54,
                backgroundColor: Color(0xFFE87A5D),
                child: Icon(
                  Icons.videocam_rounded,
                  size: 56,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                p.name,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                status,
                style: const TextStyle(color: Colors.white70, fontSize: 16),
              ),
            ],
          ),
        );
      }
    } else {
      remoteLayer = SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 66, 10, 112),
          child: GridView.builder(
            itemCount: peers.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 0.78,
            ),
            itemBuilder: (_, i) => _videoTile(peers[i]),
          ),
        ),
      );
    }

    final local = c.localRenderer;
    return Stack(
      fit: StackFit.expand,
      children: [
        remoteLayer,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.65),
                  Colors.transparent,
                ],
              ),
            ),
            child: SafeArea(bottom: false, child: _topBar(c, status)),
          ),
        ),
        Positioned(
          top: MediaQuery.of(context).padding.top + 68,
          right: 14,
          child: Container(
            key: const Key('local_video_pip'),
            width: 108,
            height: 152,
            decoration: BoxDecoration(
              color: const Color(0xFF0E1B45),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.45),
                width: 1.5,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black45,
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: (local != null && c.videoEnabled)
                ? RTCVideoView(
                    local,
                    mirror: c.frontCamera,
                    objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                  )
                : const Center(
                    child: Icon(
                      Icons.videocam_off_rounded,
                      color: Colors.white70,
                      size: 32,
                    ),
                  ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 0,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(32),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _CircleAction(
                      key: const Key('call_toggle_mute'),
                      icon: c.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                      label: c.muted ? 'Вкл.' : 'Микр.',
                      bg: c.muted ? Colors.white : Colors.white24,
                      fg: c.muted ? Colors.black : Colors.white,
                      onTap: c.toggleMute,
                    ),
                    _CircleAction(
                      key: const Key('call_toggle_video'),
                      icon: c.videoEnabled
                          ? Icons.videocam_rounded
                          : Icons.videocam_off_rounded,
                      label: 'Камера',
                      bg: c.videoEnabled ? Colors.white24 : Colors.white,
                      fg: c.videoEnabled ? Colors.white : Colors.black,
                      onTap: c.toggleVideo,
                    ),
                    _CircleAction(
                      key: const Key('call_switch_camera'),
                      icon: Icons.cameraswitch_rounded,
                      label: 'Сменить',
                      bg: Colors.white24,
                      fg: Colors.white,
                      onTap: c.switchCamera,
                    ),
                    _CircleAction(
                      key: const Key('call_toggle_speaker'),
                      icon: c.speaker
                          ? Icons.volume_up_rounded
                          : Icons.volume_down_rounded,
                      label: 'Динам.',
                      bg: c.speaker ? Colors.white : Colors.white24,
                      fg: c.speaker ? Colors.black : Colors.white,
                      onTap: c.toggleSpeaker,
                    ),
                    _CircleAction(
                      key: const Key('call_hangup'),
                      icon: Icons.call_end_rounded,
                      label: 'Сброс',
                      bg: Colors.red.shade600,
                      fg: Colors.white,
                      onTap: c.hangUp,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _audioOrIncomingBody(CallService c, String status) {
    final peers = c.participants;
    final isGroup = peers.length > 1 && c.phase != CallPhase.incoming;
    return SafeArea(
      child: Column(
        children: [
          if (c.phase != CallPhase.incoming && c.phase != CallPhase.ended)
            _topBar(c, status),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Spacer(),
                  if (c.phase == CallPhase.incoming) ...[
                    Container(
                      key: const Key('incoming_label'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        c.isVideo
                            ? 'Входящий видеозвонок • Моя семья'
                            : 'Входящий звонок • Моя семья',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                  ],
                  if (isGroup) ...[
                    Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      alignment: WrapAlignment.center,
                      children: [
                        for (final p in peers)
                          SizedBox(
                            width: 112,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircleAvatar(
                                  radius: 34,
                                  backgroundColor: const Color(0xFFE87A5D),
                                  child: Text(
                                    p.name.trim().isEmpty
                                        ? '?'
                                        : p.name
                                              .trim()
                                              .characters
                                              .first
                                              .toUpperCase(),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 26,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  p.statusLabel,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ] else ...[
                    CircleAvatar(
                      radius: 56,
                      backgroundColor: const Color(0xFFE87A5D),
                      child: Icon(
                        c.isVideo
                            ? Icons.videocam_rounded
                            : Icons.person_rounded,
                        size: 60,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      c.peerName,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      status,
                      textAlign: TextAlign.center,
                      style: Theme.of(
                        context,
                      ).textTheme.titleMedium?.copyWith(color: Colors.white70),
                    ),
                  ],
                  if (_notice != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      _notice!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.amberAccent),
                    ),
                  ],
                  const Spacer(flex: 2),
                  if (c.phase == CallPhase.incoming)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _CircleAction(
                          key: const Key('call_decline'),
                          icon: Icons.call_end_rounded,
                          label: 'Сбросить',
                          bg: Colors.red.shade600,
                          fg: Colors.white,
                          onTap: c.decline,
                        ),
                        _CircleAction(
                          key: const Key('call_accept'),
                          icon: c.isVideo
                              ? Icons.videocam_rounded
                              : Icons.call_rounded,
                          label: 'Принять',
                          bg: Colors.green.shade600,
                          fg: Colors.white,
                          onTap: _accept,
                        ),
                      ],
                    )
                  else if (c.phase != CallPhase.ended)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _CircleAction(
                          key: const Key('call_toggle_mute'),
                          icon: c.muted
                              ? Icons.mic_off_rounded
                              : Icons.mic_rounded,
                          label: c.muted ? 'Вкл. микр.' : 'Микрофон',
                          bg: c.muted ? Colors.white : Colors.white24,
                          fg: c.muted ? Colors.black : Colors.white,
                          onTap: c.toggleMute,
                        ),
                        _CircleAction(
                          key: const Key('call_toggle_speaker'),
                          icon: c.speaker
                              ? Icons.volume_up_rounded
                              : Icons.volume_down_rounded,
                          label: 'Динамик',
                          bg: c.speaker ? Colors.white : Colors.white24,
                          fg: c.speaker ? Colors.black : Colors.white,
                          onTap: c.toggleSpeaker,
                        ),
                        _CircleAction(
                          key: const Key('call_hangup'),
                          icon: Icons.call_end_rounded,
                          label: 'Завершить',
                          bg: Colors.red.shade600,
                          fg: Colors.white,
                          onTap: c.hangUp,
                        ),
                      ],
                    ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AnimatedBuilder(
        animation: widget.calls,
        builder: (context, _) {
          final c = widget.calls;
          final String status;
          switch (c.phase) {
            case CallPhase.outgoing:
              status = 'Вызываем…';
            case CallPhase.incoming:
              status = c.isVideo ? 'Входящий видеозвонок' : 'Входящий звонок';
            case CallPhase.connecting:
              status = 'Соединяем…';
            case CallPhase.active:
              status = _duration();
            case CallPhase.ended:
              status = c.endReason;
            case CallPhase.idle:
              status = '';
          }
          final showVideoUi =
              c.isVideo &&
              c.phase != CallPhase.incoming &&
              c.phase != CallPhase.ended;

          return Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFF0E1B45),
                  Color(0xFF1B3178),
                  Color(0xFF2B50AA),
                ],
              ),
            ),
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: showVideoUi
                  ? _videoBody(c, status)
                  : _audioOrIncomingBody(c, status),
            ),
          );
        },
      ),
    );
  }
}

class _CircleAction extends StatelessWidget {
  const _CircleAction({
    super.key,
    required this.icon,
    required this.label,
    required this.bg,
    required this.fg,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: bg,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 56,
              height: 56,
              child: Icon(icon, color: fg, size: 26),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 11),
        ),
      ],
    );
  }
}
