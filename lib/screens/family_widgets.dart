import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/family_models.dart';
import '../models/invite.dart';
import '../services/contacts_service.dart';
import '../state/family_controller.dart';

/// Участники семьи, которым можно позвонить: реальные (с сервера), не вы и не демо.
List<FamilyMember> callableMembers(FamilyController c) {
  if (c.calls == null || !c.isSynced) return const [];
  return c.members.where((m) => !m.isCurrentUser && !m.isDemo).toList();
}

Future<void> startFamilyCall(
  BuildContext context,
  FamilyController controller,
  String userId,
  String name, {
  bool video = false,
}) async {
  final calls = controller.calls;
  if (calls == null) return;
  final messenger = ScaffoldMessenger.of(context);
  final err = await calls.startCall(userId, name, video: video);
  if (err != null) {
    messenger.showSnackBar(SnackBar(content: Text(err)));
  }
}

/// Строка участника семьи с круглой кнопкой звонка.
class FamilyCallTile extends StatelessWidget {
  const FamilyCallTile({
    super.key,
    required this.controller,
    required this.member,
  });

  final FamilyController controller;
  final FamilyMember member;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final initial = member.name.trim().isEmpty
        ? '?'
        : member.name.trim().characters.first.toUpperCase();
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: colors.primaryContainer,
        foregroundColor: colors.onPrimaryContainer,
        child: Text(initial),
      ),
      title: Text(member.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: const Text('Участник семьи'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton.filledTonal(
            key: Key('family_call_${member.id}'),
            tooltip: 'Позвонить',
            icon: const Icon(Icons.call_rounded),
            onPressed: () =>
                startFamilyCall(context, controller, member.id, member.name),
          ),
          const SizedBox(width: 6),
          IconButton.filled(
            key: Key('family_video_call_${member.id}'),
            tooltip: 'Видеозвонок',
            icon: const Icon(Icons.videocam_rounded),
            onPressed: () => startFamilyCall(
              context,
              controller,
              member.id,
              member.name,
              video: true,
            ),
          ),
        ],
      ),
    );
  }
}

/// Приглашение: SMS на номер контакта / «Поделиться» / копирование.
Future<void> showInviteSheet(
  BuildContext context,
  FamilyController controller, {
  PhoneContact? contact,
}) async {
  final profile = controller.profile;
  if (profile == null) return;
  final text = buildInviteText(
    code: profile.inviteCode,
    familyName: profile.familyName,
  );
  final messenger = ScaffoldMessenger.of(context);
  void say(String s) => messenger.showSnackBar(SnackBar(content: Text(s)));

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              contact == null
                  ? 'Пригласить в семью'
                  : 'Пригласить: ${contact.name}',
              style: Theme.of(ctx).textTheme.titleLarge,
            ),
            if (contact != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(contact.number),
              ),
            const SizedBox(height: 12),
            if (!controller.isSynced)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text(
                  'Эта семья существует только на этом телефоне (демо или без сервера): '
                  'по такому коду никто не сможет войти. Создайте семью на сервере.',
                ),
              ),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(text),
            ),
            const SizedBox(height: 14),
            if (contact != null)
              FilledButton.icon(
                key: const Key('invite_sms'),
                icon: const Icon(Icons.sms_rounded),
                label: const Text('Отправить по SMS'),
                onPressed: () async {
                  Navigator.of(ctx).pop();
                  final err = await NativeBridge.sendSms(contact.number, text);
                  if (err != null) say(err);
                },
              ),
            if (contact != null) const SizedBox(height: 8),
            FilledButton.tonalIcon(
              key: const Key('invite_share'),
              icon: const Icon(Icons.share_rounded),
              label: const Text('Поделиться (мессенджер, почта…)'),
              onPressed: () async {
                Navigator.of(ctx).pop();
                final err = await NativeBridge.shareText(text);
                if (err != null) say(err);
              },
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Скопировать текст'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: text));
                if (ctx.mounted) Navigator.of(ctx).pop();
                say('Текст приглашения скопирован');
              },
            ),
          ],
        ),
      ),
    ),
  );
}

/// Прокручиваемый экран: верхние части (header) + «Телефонная книга» с разрешением, поиском и списком.
class PhoneBookView extends StatefulWidget {
  const PhoneBookView({
    super.key,
    required this.contacts,
    required this.headerSlivers,
    required this.onInvite,
    this.title = 'Телефонная книга',
  });

  final PhoneContactsController contacts;
  final List<Widget> headerSlivers;
  final void Function(PhoneContact contact) onInvite;
  final String title;

  @override
  State<PhoneBookView> createState() => _PhoneBookViewState();
}

class _PhoneBookViewState extends State<PhoneBookView> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Widget _permissionCard(BuildContext context) {
    final c = widget.contacts;
    final permanent = c.access == ContactsAccess.permanentlyDenied;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.contacts_rounded),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Нужен доступ к контактам',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              permanent
                  ? 'Доступ к контактам запрещён. Откройте настройки приложения → «Разрешения» → «Контакты» и включите доступ.'
                  : 'Чтобы показать телефонную книгу и быстро приглашать близких, приложению нужно прочитать список контактов. '
                        'Контакты остаются на телефоне и никуда не отправляются.',
            ),
            if (c.error != null) ...[
              const SizedBox(height: 6),
              Text(
                c.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            if (permanent)
              FilledButton.icon(
                key: const Key('contacts_open_settings'),
                icon: const Icon(Icons.settings_rounded),
                label: const Text('Открыть настройки приложения'),
                onPressed: c.openSettings,
              )
            else
              FilledButton.icon(
                key: const Key('contacts_allow'),
                icon: const Icon(Icons.lock_open_rounded),
                label: const Text('Разрешить доступ к контактам'),
                onPressed: c.request,
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.contacts,
      builder: (context, _) {
        final c = widget.contacts;
        final list = c.granted
            ? c.search(_search.text)
            : const <PhoneContact>[];
        final theme = Theme.of(context);
        return CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            ...widget.headerSlivers,
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (c.granted)
                      IconButton(
                        tooltip: 'Обновить контакты',
                        icon: const Icon(Icons.refresh_rounded),
                        onPressed: c.loading ? null : c.reload,
                      ),
                  ],
                ),
              ),
            ),
            if (!c.granted)
              SliverToBoxAdapter(child: _permissionCard(context))
            else ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    key: const Key('contacts_search'),
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Поиск по имени или номеру',
                      prefixIcon: const Icon(Icons.search_rounded),
                      border: const OutlineInputBorder(),
                      isDense: true,
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => setState(_search.clear),
                            ),
                    ),
                  ),
                ),
              ),
              if (c.loading && c.contacts.isEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              else if (list.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      c.error ??
                          (c.contacts.isEmpty
                              ? 'В телефонной книге нет контактов с номерами.'
                              : 'Ничего не найдено.'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                SliverList.builder(
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final p = list[i];
                    return ListTile(
                      leading: CircleAvatar(
                        child: Text(
                          p.name.trim().isEmpty
                              ? '?'
                              : p.name.trim().characters.first.toUpperCase(),
                        ),
                      ),
                      title: Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(p.number),
                      trailing: FilledButton.tonal(
                        onPressed: () => widget.onInvite(p),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text('Пригласить'),
                      ),
                      onTap: () => widget.onInvite(p),
                    );
                  },
                ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        );
      },
    );
  }
}
