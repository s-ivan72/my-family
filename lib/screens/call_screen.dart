import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../models/family_models.dart';
import '../services/call_service.dart';
import '../state/family_controller.dart';
import 'call_palette.dart';
import 'family_widgets.dart';
import 'member_avatar.dart';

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
                      return ListTile(
                        key: Key('add_participant_${m.id}'),
                        leading: MemberAvatar(
                          controller: ctrl,
                          photoKey: m.id,
                          name: m.name,
                        ),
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
                              content: Text(err ?? 'Приглашаем ${m.name}…'),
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

  /// Крупное круглое фото (или буква) собеседника с мягкой белой окантовкой.
  Widget _bigAvatar(String peerId, String name, double radius) {
    return MemberAvatar(
      key: Key('call_avatar_$peerId'),
      controller: widget.controller,
      photoKey: peerId,
      name: name,
      radius: radius,
      fallbackColor: const Color(0xFFD96B43),
      ringColor: CallPalette.glassBorder,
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
                backgroundColor: CallPalette.glass,
                foregroundColor: Colors.white,
                side: const BorderSide(color: CallPalette.glassBorder),
              ),
              icon: const Icon(Icons.person_add_rounded, color: Colors.white),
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
                  colors: [CallPalette.bgTop, CallPalette.bgMid],
                ),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _bigAvatar(p.id, p.name, 34),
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
              _bigAvatar(p.id, p.name, 56),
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
                colors: [Colors.black54, Colors.transparent],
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
              color: CallPalette.bgTop,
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
        const Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 210,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Colors.black54, Colors.transparent],
                ),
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
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _CircleAction(
                      key: const Key('call_toggle_mute'),
                      icon: c.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                      label: c.muted ? 'Вкл.' : 'Микр.',
                      active: c.muted,
                      onTap: c.toggleMute,
                    ),
                    _CircleAction(
                      key: const Key('call_toggle_video'),
                      icon: c.videoEnabled
                          ? Icons.videocam_rounded
                          : Icons.videocam_off_rounded,
                      label: 'Камера',
                      active: !c.videoEnabled,
                      onTap: c.toggleVideo,
                    ),
                    _CircleAction(
                      key: const Key('call_switch_camera'),
                      icon: Icons.cameraswitch_rounded,
                      label: 'Сменить',
                      onTap: c.switchCamera,
                    ),
                    _CircleAction(
                      key: const Key('call_toggle_speaker'),
                      icon: c.speaker
                          ? Icons.volume_up_rounded
                          : Icons.volume_down_rounded,
                      label: 'Динам.',
                      active: c.speaker,
                      onTap: c.toggleSpeaker,
                    ),
                    _CircleAction(
                      key: const Key('call_hangup'),
                      icon: Icons.call_end_rounded,
                      label: 'Сброс',
                      kind: _ActionKind.hangup,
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
                                _bigAvatar(p.id, p.name, 34),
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
                    _bigAvatar(
                      peers.isNotEmpty ? peers.first.id : '',
                      c.peerName,
                      64,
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
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(color: Colors.white70),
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
                          kind: _ActionKind.hangup,
                          onTap: c.decline,
                        ),
                        _CircleAction(
                          key: const Key('call_accept'),
                          icon: c.isVideo
                              ? Icons.videocam_rounded
                              : Icons.call_rounded,
                          label: 'Принять',
                          kind: _ActionKind.accept,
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
                          active: c.muted,
                          onTap: c.toggleMute,
                        ),
                        _CircleAction(
                          key: const Key('call_toggle_speaker'),
                          icon: c.speaker
                              ? Icons.volume_up_rounded
                              : Icons.volume_down_rounded,
                          label: 'Динамик',
                          active: c.speaker,
                          onTap: c.toggleSpeaker,
                        ),
                        _CircleAction(
                          key: const Key('call_hangup'),
                          icon: Icons.call_end_rounded,
                          label: 'Завершить',
                          kind: _ActionKind.hangup,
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
                  CallPalette.bgTop,
                  CallPalette.bgMid,
                  CallPalette.bgBottom,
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

enum _ActionKind { glass, accept, hangup }

/// Круглая кнопка экрана звонка. Обычная — «стеклянная» с белой иконкой;
/// активная — чисто белый круг с тёмно-синей иконкой; «Принять» — изумруд; «Сбросить» — рубин.
class _CircleAction extends StatelessWidget {
  const _CircleAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.kind = _ActionKind.glass,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final _ActionKind kind;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    final Color border;
    switch (kind) {
      case _ActionKind.accept:
        bg = CallPalette.voice;
        fg = Colors.white;
        border = Colors.white24;
      case _ActionKind.hangup:
        bg = CallPalette.hangup;
        fg = Colors.white;
        border = Colors.white24;
      case _ActionKind.glass:
        bg = active ? Colors.white : CallPalette.glass;
        fg = active ? CallPalette.activeIcon : Colors.white;
        border = active ? Colors.white : CallPalette.glassBorder;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: bg,
          shape: CircleBorder(side: BorderSide(color: border, width: 1.2)),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 58,
              height: 58,
              child: Icon(icon, color: fg, size: 26),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
