import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/invite.dart';
import '../services/contacts_service.dart';
import '../state/family_controller.dart';
import 'family_widgets.dart';
import 'subscription_screen.dart';

class InviteTab extends StatelessWidget {
  const InviteTab({
    super.key,
    required this.controller,
    required this.contacts,
    this.onOpenPlan,
  });

  final FamilyController controller;
  final PhoneContactsController contacts;
  final VoidCallback? onOpenPlan;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final profile = controller.profile;
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        if (profile == null) {
          return const Center(
            child: Text('Сначала создайте семью или войдите по коду.'),
          );
        }
        final blocked = controller.isAddingMemberBlocked;
        if (blocked) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                key: const Key('invite_limit_banner'),
                color: const Color(0xFFFFF1EC),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Нужна семейная подписка',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'На бесплатном тарифе доступно до $kFreeFamilyMemberLimit участников семьи. '
                        'Чтобы пригласить 3-го и следующих близких, оформите семейную подписку '
                        '(199 ₽/мес или 1 490 ₽/год).',
                      ),
                      if (onOpenPlan != null) ...[
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            key: const Key('invite_open_plan_button'),
                            onPressed: onOpenPlan,
                            child: const Text('Оформить подписку'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        }
        final code = profile.inviteCode;
        final text = buildInviteText(
          code: code,
          familyName: profile.familyName,
        );
        return PhoneBookView(
          controller: controller,
          contacts: contacts,
          title: 'Выберите контакт',
          onInvite: (p) => showInviteSheet(context, controller, contact: p),
          headerSlivers: [
            SliverToBoxAdapter(
              child: Card(
                margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Код вашей семьи',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        code,
                        key: const Key('invite_code_text'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 40,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 6,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      FilledButton.tonalIcon(
                        key: const Key('invite_copy_code'),
                        icon: const Icon(Icons.copy_rounded),
                        label: const Text('Скопировать код'),
                        onPressed: () async {
                          final m = ScaffoldMessenger.of(context);
                          await Clipboard.setData(ClipboardData(text: code));
                          m.showSnackBar(
                            SnackBar(content: Text('Код $code скопирован')),
                          );
                        },
                      ),
                      if (!controller.isSynced) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Эта семья только на этом телефоне (демо или без сервера): по её коду никто не войдёт.',
                          style: TextStyle(color: colors.error),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Text(
                        'Текст приглашения',
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(text),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.copy_rounded),
                              label: const Text('Копировать'),
                              onPressed: () async {
                                final m = ScaffoldMessenger.of(context);
                                await Clipboard.setData(
                                  ClipboardData(text: text),
                                );
                                m.showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Текст приглашения скопирован',
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              key: const Key('invite_share_main'),
                              icon: const Icon(Icons.share_rounded),
                              label: const Text('Поделиться'),
                              onPressed: () =>
                                  showInviteSheet(context, controller),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
