import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/invite.dart';
import '../services/contacts_service.dart';
import '../state/family_controller.dart';
import 'family_widgets.dart';

class InviteTab extends StatelessWidget {
  const InviteTab({
    super.key,
    required this.controller,
    required this.contacts,
  });

  final FamilyController controller;
  final PhoneContactsController contacts;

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
        final code = profile.inviteCode;
        final text = buildInviteText(
          code: code,
          familyName: profile.familyName,
        );
        return PhoneBookView(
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
