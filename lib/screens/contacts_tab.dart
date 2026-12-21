import 'package:material_ui/material_ui.dart';

import '../services/contacts_service.dart';
import '../state/family_controller.dart';
import 'family_widgets.dart';

class ContactsTab extends StatelessWidget {
  const ContactsTab({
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
        final theme = Theme.of(context);
        final family = callableMembers(controller);
        return PhoneBookView(
          contacts: contacts,
          onInvite: (p) => showInviteSheet(context, controller, contact: p),
          headerSlivers: [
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
