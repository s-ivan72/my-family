import 'package:material_ui/material_ui.dart';

import '../services/contacts_service.dart';
import '../state/family_controller.dart';
import 'family_widgets.dart';
import 'subscription_screen.dart';

class ContactsTab extends StatelessWidget {
  const ContactsTab({
    super.key,
    required this.controller,
    required this.contacts,
    required this.onOpenInvite,
    this.onLimitBlocked,
  });

  final FamilyController controller;
  final PhoneContactsController contacts;
  final VoidCallback onOpenInvite;
  final VoidCallback? onLimitBlocked;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final theme = Theme.of(context);
        final family = callableMembers(controller);
        return PhoneBookView(
          controller: controller,
          contacts: contacts,
          onInvite: (p) {
            if (controller.isAddingMemberBlocked) {
              (onLimitBlocked ?? onOpenInvite)();
              return;
            }
            showInviteSheet(context, controller, contact: p);
          },
          headerSlivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: FilledButton.icon(
                  key: const Key('contacts_invite_button'),
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                  label: const Text('Пригласить в семью'),
                  onPressed: onOpenInvite,
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text(
                  'Семья',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            if (family.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Text(
                    controller.isSynced
                        ? 'В семье пока никого, кроме вас. Пригласите близких из телефонной книги ниже.'
                        : 'Семья не подключена к серверу: звонки доступны, когда в семью зашли реальные участники.',
                  ),
                ),
              )
            else
              SliverList.builder(
                itemCount: family.length,
                itemBuilder: (_, i) =>
                    FamilyCallTile(controller: controller, member: family[i]),
              ),
          ],
        );
      },
    );
  }
}
