import 'package:material_ui/material_ui.dart';

import '../models/call_log.dart';
import '../state/family_controller.dart';
import 'family_widgets.dart';

class CallsTab extends StatelessWidget {
  const CallsTab({
    super.key,
    required this.controller,
    required this.onOpenInvite,
  });

  final FamilyController controller;
  final VoidCallback onOpenInvite;

  IconData _icon(CallLogEntry e) {
    if (e.incoming) {
      return e.isMissed
          ? Icons.call_missed_rounded
          : Icons.call_received_rounded;
    }
    return e.outcome == CallOutcome.answered
        ? Icons.call_made_rounded
        : Icons.call_missed_outgoing_rounded;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        final family = callableMembers(controller);
        final log = controller.callLog;
        final byId = {for (final m in family) m.id: m};

        Widget header(String t, {Widget? trailing}) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  t,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
        );

        return RefreshIndicator(
          onRefresh: () => controller.syncNow(),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              header('Позвонить семье'),
              if (!controller.isSynced)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text(
                    'Семья не подключена к серверу. Звонки работают в семье на сервере: '
                    'создайте семью или войдите по коду.',
                  ),
                )
              else if (family.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'В семье пока никого, кроме вас. Пригласите близких, и здесь появится кнопка звонка.',
                      ),
                      const SizedBox(height: 8),
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.person_add_alt_1_rounded),
                        label: const Text('Пригласить в семью'),
                        onPressed: onOpenInvite,
                      ),
                    ],
                  ),
                )
              else
                for (final m in family)
                  FamilyCallTile(controller: controller, member: m),
              const Divider(height: 24),
              header(
                'История вызовов',
                trailing: IconButton(
                  tooltip: 'Обновить',
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: () => controller.syncNow(),
                ),
              ),
              if (log.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
                  child: Text(
                    'Звонков пока не было. Здесь появятся входящие, исходящие и пропущенные вызовы '
                    'с вашей семьёй. История хранится на этом телефоне.',
                  ),
                )
              else ...[
                for (final e in log)
                  Builder(
                    builder: (context) {
                      final member = byId[e.peerId];
                      final name = member?.name ?? e.peerName;
                      final bad =
                          e.isMissed ||
                          e.outcome == CallOutcome.failed ||
                          e.outcome == CallOutcome.noAnswer ||
                          e.outcome == CallOutcome.busy;
                      return ListTile(
                        key: Key('call_log_${e.id}'),
                        leading: CircleAvatar(
                          backgroundColor: bad
                              ? colors.errorContainer
                              : colors.secondaryContainer,
                          foregroundColor: bad
                              ? colors.onErrorContainer
                              : colors.onSecondaryContainer,
                          child: Icon(_icon(e)),
                        ),
                        title: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: e.isMissed
                              ? TextStyle(
                                  color: colors.error,
                                  fontWeight: FontWeight.bold,
                                )
                              : null,
                        ),
                        subtitle: Text(
                          '${e.directionLabel} • ${e.typeLabel} • ${e.statusLabel}\n${formatCallWhen(e.at)}',
                        ),
                        isThreeLine: true,
                        trailing: member == null
                            ? null
                            : IconButton.filledTonal(
                                key: Key('call_redial_${e.id}'),
                                tooltip: e.isVideo
                                    ? 'Перезвонить по видео'
                                    : 'Перезвонить',
                                icon: Icon(
                                  e.isVideo
                                      ? Icons.videocam_rounded
                                      : Icons.call_rounded,
                                ),
                                onPressed: () => startFamilyCall(
                                  context,
                                  controller,
                                  member.id,
                                  member.name,
                                  video: e.isVideo,
                                ),
                              ),
                      );
                    },
                  ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: TextButton.icon(
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text('Очистить историю'),
                    onPressed: controller.clearCallLog,
                  ),
                ),
              ],
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }
}
