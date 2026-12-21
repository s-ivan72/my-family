import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/call_service.dart';

class CallScreen extends StatefulWidget {
  const CallScreen({super.key, required this.calls});

  final CallService calls;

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

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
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
              status = 'Входящий звонок';
            case CallPhase.connecting:
              status = 'Соединяем…';
            case CallPhase.active:
              status = _duration();
            case CallPhase.ended:
              status = c.endReason;
            case CallPhase.idle:
              status = '';
          }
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
              body: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      const Spacer(),
                      CircleAvatar(
                        radius: 56,
                        backgroundColor: const Color(0xFFE87A5D),
                        child: const Icon(
                          Icons.person_rounded,
                          size: 64,
                          color: Colors.white,
                        ),
                      ),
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
                          child: const Text(
                            'Входящий звонок • Моя семья',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        c.peerName,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        status,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(color: Colors.white70),
                      ),
                      if (_notice != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _notice!,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.orange.shade200),
                        ),
                      ],
                      const Spacer(),
                      if (c.phase == CallPhase.incoming)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _RoundButton(
                              key: const Key('call_decline'),
                              icon: Icons.call_end_rounded,
                              color: Colors.red.shade700,
                              label: 'Отклонить',
                              onTap: c.decline,
                            ),
                            _RoundButton(
                              key: const Key('call_accept'),
                              icon: Icons.call_rounded,
                              color: Colors.green.shade700,
                              label: 'Принять',
                              onTap: _accept,
                            ),
                          ],
                        )
                      else if (c.phase != CallPhase.ended)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _RoundButton(
                              key: const Key('call_mute'),
                              icon: c.muted
                                  ? Icons.mic_off_rounded
                                  : Icons.mic_rounded,
                              color: c.muted
                                  ? Colors.orange.shade800
                                  : colors.secondary,
                              label: c.muted ? 'Включить звук' : 'Без звука',
                              onTap: c.toggleMute,
                            ),
                            _RoundButton(
                              key: const Key('call_hangup'),
                              icon: Icons.call_end_rounded,
                              color: Colors.red.shade700,
                              label: 'Завершить',
                              onTap: c.hangUp,
                            ),
                            _RoundButton(
                              key: const Key('call_speaker'),
                              icon: c.speaker
                                  ? Icons.volume_up_rounded
                                  : Icons.volume_down_rounded,
                              color: c.speaker
                                  ? colors.primary
                                  : colors.secondary,
                              label: c.speaker ? 'Динамик' : 'Телефон',
                              onTap: c.toggleSpeaker,
                            ),
                          ],
                        ),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: color,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 72,
              height: 72,
              child: Icon(icon, color: Colors.white, size: 34),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: const TextStyle(color: Colors.white)),
      ],
    );
  }
}
