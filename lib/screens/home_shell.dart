import 'package:material_ui/material_ui.dart';

import '../models/family_models.dart';
import '../services/call_service.dart';
import '../state/family_controller.dart';
import 'call_screen.dart';
import 'chat_tab.dart';
import 'map_tab.dart';
import 'settings_tab.dart';
import 'zones_tab.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.controller});

  final FamilyController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;
  bool _callShown = false;

  @override
  void initState() {
    super.initState();
    widget.controller.calls?.addListener(_onCallChanged);
    widget.controller.addListener(_onControllerChanged);
    _seenChatOpen = widget.controller.chatOpenRequests;
    // Приложение запущено нажатием на уведомление: открываем чат.
    if (_seenChatOpen > 0) _selectedIndex = 2;
    widget.controller.chatTabVisible = _selectedIndex == 2;
  }

  int _seenChatOpen = 0;
  int _seenIncoming = 0;

  void _onControllerChanged() {
    final c = widget.controller;
    if (c.incomingSeq != _seenIncoming && mounted) {
      _seenIncoming = c.incomingSeq;
      if (_selectedIndex != 2) {
        final m = ScaffoldMessenger.of(context);
        m.hideCurrentSnackBar();
        m.showSnackBar(
          SnackBar(
            content: Text(
              c.incomingBanner,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            duration: const Duration(seconds: 6),
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: 'Открыть',
              onPressed: () => setState(() => _selectedIndex = 2),
            ),
          ),
        );
      }
    }
    if (c.chatOpenRequests != _seenChatOpen && mounted) {
      _seenChatOpen = c.chatOpenRequests;
      c.chatTabVisible = true;
      setState(() => _selectedIndex = 2);
    }
  }

  @override
  void dispose() {
    widget.controller.calls?.removeListener(_onCallChanged);
    widget.controller.removeListener(_onControllerChanged);
    widget.controller.chatTabVisible = false;
    super.dispose();
  }

  void _onCallChanged() {
    final calls = widget.controller.calls;
    if (calls == null || !mounted) return;
    if (calls.phase != CallPhase.idle && !_callShown) {
      _callShown = true;
      Navigator.of(context)
          .push(
            MaterialPageRoute<void>(
              fullscreenDialog: true,
              builder: (_) => CallScreen(calls: calls),
            ),
          )
          .then((_) => _callShown = false);
    } else if (calls.phase == CallPhase.idle && _callShown) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _confirmAndSendSos() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(
          Icons.warning_amber_rounded,
          color: Colors.red.shade700,
          size: 36,
        ),
        title: const Text('Отправить сигнал SOS?'),
        content: const Text(
          'В семейный чат будет отправлено экстренное сообщение с текущим временем и координатами.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Отправить SOS'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await widget.controller.triggerSos();
      if (!mounted) return;
      setState(() => _selectedIndex = 2);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Сигнал SOS отправлен в семейный чат'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    widget.controller.chatTabVisible = _selectedIndex == 2;
    if (_selectedIndex == 2 && widget.controller.unreadCount > 0) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => widget.controller.clearUnread(),
      );
    }
    final unread = widget.controller.unreadCount;
    final familyName = widget.controller.profile?.familyName ?? 'Моя семья';
    final tabs = [
      MapTab(controller: widget.controller),
      ZonesTab(controller: widget.controller),
      ChatTab(controller: widget.controller),
      SettingsTab(controller: widget.controller),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              familyName,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            const Text(
              'Моя семья • $appVersionLabel',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: FilledButton.icon(
              key: const Key('sos_button'),
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red.shade700,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: _confirmAndSendSos,
              icon: const Icon(Icons.sos_rounded, size: 20),
              label: const Text(
                'SOS',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
      body: IndexedStack(index: _selectedIndex, children: tabs),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (i) {
          if (i == 2) ScaffoldMessenger.of(context).hideCurrentSnackBar();
          setState(() => _selectedIndex = i);
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.map_outlined),
            selectedIcon: Icon(Icons.map_rounded),
            label: 'Карта',
          ),
          const NavigationDestination(
            icon: Icon(Icons.radar_outlined),
            selectedIcon: Icon(Icons.radar_rounded),
            label: 'Зоны',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: unread > 0,
              label: Text(unread > 99 ? '99+' : '$unread'),
              child: const Icon(Icons.chat_bubble_outline_rounded),
            ),
            selectedIcon: const Icon(Icons.chat_bubble_rounded),
            label: 'Чат',
          ),
          const NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings_rounded),
            label: 'Настройки',
          ),
        ],
      ),
    );
  }
}
