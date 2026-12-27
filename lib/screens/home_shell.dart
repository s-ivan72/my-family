import 'package:material_ui/material_ui.dart';

import '../models/family_models.dart';
import '../services/call_service.dart';
import '../services/contacts_service.dart';
import '../state/family_controller.dart';
import 'call_screen.dart';
import 'calls_tab.dart';
import 'chat_tab.dart';
import 'contacts_tab.dart';
import 'invite_tab.dart';
import 'member_avatar.dart';
import 'map_tab.dart';
import 'settings_tab.dart';
import 'subscription_screen.dart';
import 'zones_tab.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.controller});

  final FamilyController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  // Порядок вкладок внизу: Карта (0), Чат (1), Вызовы (2), Контакты (3).
  // Зоны, Настройки и Пригласить открываются отдельными экранами из бокового меню.
  static const int _chatIndex = 1;

  int _selectedIndex = 0;
  // Карта развёрнута на весь экран кнопкой на карте.
  bool _mapFullscreen = false;
  bool _callShown = false;
  // Сколько отдельных экранов (Зоны, Настройки, Пригласить) открыто поверх вкладок.
  int _pushedScreens = 0;
  bool get _chatVisible => _selectedIndex == _chatIndex && _pushedScreens == 0;
  final PhoneContactsController _contacts = PhoneContactsController();

  @override
  void initState() {
    super.initState();
    widget.controller.calls?.addListener(_onCallChanged);
    widget.controller.addListener(_onControllerChanged);
    _seenChatOpen = widget.controller.chatOpenRequests;
    // Приложение запущено нажатием на уведомление: открываем чат.
    if (_seenChatOpen > 0) _selectedIndex = _chatIndex;
    widget.controller.chatTabVisible = _chatVisible;
    _contacts.init();
  }

  bool _planNoticeShown = false;
  int _seenChatOpen = 0;
  int _seenIncoming = 0;

  void _onControllerChanged() {
    final c = widget.controller;
    if (!_planNoticeShown &&
        mounted &&
        c.isSynced &&
        isOverFreeLimit(c.realMemberCount) &&
        !c.hasActiveSubscription) {
      _planNoticeShown = true;
      final m = ScaffoldMessenger.of(context);
      m.showSnackBar(
        SnackBar(
          content: const Text(
            'В семье больше 2 участников: это семейный тариф.',
          ),
          duration: const Duration(seconds: 8),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(label: 'Подробнее', onPressed: _openPlan),
        ),
      );
    }
    if (c.incomingSeq != _seenIncoming && mounted) {
      _seenIncoming = c.incomingSeq;
      if (_selectedIndex != _chatIndex) {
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
            action: SnackBarAction(label: 'Открыть', onPressed: _showChat),
          ),
        );
      }
    }
    if (c.chatOpenRequests != _seenChatOpen && mounted) {
      _seenChatOpen = c.chatOpenRequests;
      _showChat();
    }
  }

  /// Переходит на вкладку «Чат», закрывая открытые поверх неё экраны меню.
  void _showChat() {
    if (!mounted) return;
    if (_pushedScreens > 0 && !_callShown) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    setState(() => _selectedIndex = _chatIndex);
    widget.controller.chatTabVisible = _chatVisible;
  }

  Future<void> _openScreen(String title, Widget body) async {
    _pushedScreens++;
    widget.controller.chatTabVisible = false;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: body,
        ),
      ),
    );
    _pushedScreens--;
    if (mounted) setState(() {});
  }

  void _openFromDrawer(String title, Widget body) {
    Navigator.of(context).pop(); // закрыть меню
    _openScreen(title, body);
  }

  void _openPlan() => _openScreen(
    'Семейная подписка',
    ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => SubscriptionScreen(
        memberCount: widget.controller.realMemberCount,
        subscriptions: widget.controller.subscriptions,
      ),
    ),
  );

  Future<void> _showLimitDialog() async {
    final n = widget.controller.realMemberCount;
    final openPlan = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('limit_dialog'),
        title: const Text('Нужна семейная подписка'),
        content: Text(
          'Бесплатно можно добавить до $kFreeFamilyMemberLimit участников семьи. '
          'В вашей семье сейчас $n. Чтобы пригласить 3-го и следующих близких, '
          'оформите семейную подписку (199 ₽/мес или 1 490 ₽/год).',
        ),
        actions: [
          TextButton(
            key: const Key('limit_cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            key: const Key('limit_open_plan'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Оформить подписку'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (openPlan == true) {
      _openPlan();
    }
  }

  Future<void> _openInvite() async {
    final c = widget.controller;
    if (c.isAddingMemberBlocked) {
      await _showLimitDialog();
      return;
    }
    _openScreen(
      'Пригласить',
      InviteTab(controller: c, contacts: _contacts, onOpenPlan: _openPlan),
    );
  }

  @override
  void dispose() {
    widget.controller.calls?.removeListener(_onCallChanged);
    widget.controller.removeListener(_onControllerChanged);
    widget.controller.chatTabVisible = false;
    _contacts.dispose();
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
              builder: (_) =>
                  CallScreen(calls: calls, controller: widget.controller),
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
      _showChat();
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
    widget.controller.chatTabVisible = _chatVisible;
    if (_chatVisible && widget.controller.unreadCount > 0) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => widget.controller.clearUnread(),
      );
    }
    final unread = widget.controller.unreadCount;
    final familyName = widget.controller.profile?.familyName ?? 'Моя семья';
    final profile = widget.controller.profile;
    final tabs = [
      MapTab(
        controller: widget.controller,
        fullscreen: _mapFullscreen,
        onToggleFullscreen: () =>
            setState(() => _mapFullscreen = !_mapFullscreen),
      ),
      ColoredBox(
        color: const Color(0xFFEAF0FB),
        child: ChatTab(controller: widget.controller),
      ),
      CallsTab(controller: widget.controller, onOpenInvite: _openInvite),
      ContactsTab(
        controller: widget.controller,
        contacts: _contacts,
        onOpenInvite: _openInvite,
        onLimitBlocked: _showLimitDialog,
      ),
    ];

    final mapFullscreen = _mapFullscreen && _selectedIndex == 0;

    return PopScope(
      // Системная кнопка «назад» сначала сворачивает карту.
      canPop: !mapFullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mapFullscreen) {
          setState(() => _mapFullscreen = false);
        }
      },
      child: Scaffold(
        drawer: _buildDrawer(context, profile, familyName),
        appBar: mapFullscreen
            ? null
            : AppBar(
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      familyName,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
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
        // SafeArea всегда на месте, чтобы при переключении полного экрана
        // дерево вкладок не пересоздавалось и карта сохраняла положение.
        body: SafeArea(
          top: mapFullscreen,
          bottom: mapFullscreen,
          child: IndexedStack(index: _selectedIndex, children: tabs),
        ),
        bottomNavigationBar: mapFullscreen
            ? null
            : NavigationBar(
                selectedIndex: _selectedIndex,
                onDestinationSelected: (i) {
                  if (i == _chatIndex) {
                    ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  }
                  setState(() => _selectedIndex = i);
                },
                destinations: [
                  const NavigationDestination(
                    icon: Icon(Icons.map_outlined),
                    selectedIcon: Icon(Icons.map_rounded),
                    label: 'Карта',
                  ),
                  NavigationDestination(
                    icon: Badge(
                      isLabelVisible: unread > 0,
                      label: Text(unread > 99 ? '99+' : '$unread'),
                      child: const Icon(Icons.chat_bubble_outline_rounded),
                    ),
                    selectedIcon: Badge(
                      isLabelVisible: unread > 0,
                      label: Text(unread > 99 ? '99+' : '$unread'),
                      child: const Icon(Icons.chat_bubble_rounded),
                    ),
                    label: 'Чат',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.call_outlined),
                    selectedIcon: Icon(Icons.call_rounded),
                    label: 'Вызовы',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.contacts_outlined),
                    selectedIcon: Icon(Icons.contacts_rounded),
                    label: 'Контакты',
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildDrawer(
    BuildContext context,
    FamilyProfile? profile,
    String familyName,
  ) {
    final theme = Theme.of(context);
    return Drawer(
      key: const Key('main_drawer'),
      child: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF2B50AA),
                    Color(0xFF5B6FC9),
                    Color(0xFFE87A5D),
                  ],
                ),
              ),
              padding: EdgeInsets.fromLTRB(
                20,
                MediaQuery.of(context).padding.top + 20,
                20,
                18,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MemberAvatar(
                    controller: widget.controller,
                    photoKey: kMyPhotoKey,
                    name: profile?.userName ?? '',
                    radius: 30,
                    editable: profile != null,
                    fallbackColor: const Color(0x44FFFFFF),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    profile?.userName ?? 'Гость',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    familyName,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: Colors.white,
                    ),
                  ),
                  if (profile != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Код семьи: ${profile.inviteCode}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            ListTile(
              key: const Key('drawer_zones'),
              leading: const Icon(Icons.radar_rounded),
              title: const Text('Зоны'),
              onTap: () => _openFromDrawer(
                'Геозоны',
                ZonesTab(controller: widget.controller),
              ),
            ),
            ListTile(
              key: const Key('drawer_settings'),
              leading: const Icon(Icons.settings_rounded),
              title: const Text('Настройки'),
              onTap: () => _openFromDrawer(
                'Настройки',
                SettingsTab(
                  controller: widget.controller,
                  onOpenPlan: _openPlan,
                ),
              ),
            ),
            ListTile(
              key: const Key('drawer_invite'),
              leading: const Icon(Icons.person_add_alt_1_rounded),
              title: const Text('Пригласить в семью'),
              onTap: () {
                Navigator.of(context).pop();
                _openInvite();
              },
            ),
            ListTile(
              key: const Key('drawer_plan'),
              leading: const Icon(Icons.workspace_premium_rounded),
              title: const Text('Тариф и подписка'),
              onTap: () {
                Navigator.of(context).pop();
                _openPlan();
              },
            ),
          ],
        ),
      ),
    );
  }
}
