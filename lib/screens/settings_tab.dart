import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../models/family_models.dart';
import '../services/call_alert_service.dart';
import '../state/family_controller.dart';
import 'subscription_screen.dart';

class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key, required this.controller, this.onOpenPlan});

  final FamilyController controller;
  final VoidCallback? onOpenPlan;

  Future<void> _copyInviteCode(BuildContext context, String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Код семьи $code скопирован')));
  }

  @override
  Widget build(BuildContext context) {
    final profile = controller.profile;
    final settings = controller.settings;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (profile != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    profile.familyName,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Участник: ${profile.userName}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    !controller.isSynced
                        ? 'Режим: локальная семья (без синхронизации)'
                        : controller.syncError != null
                        ? 'Сервер: ошибка. ${controller.syncError!}'
                        : controller.lastSyncAt == null
                        ? 'Сервер: подключаемся...'
                        : 'Сервер: синхронизировано в ${formatTimeHm(controller.lastSyncAt!)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: controller.syncError != null
                          ? colors.error
                          : colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Код приглашения в семью',
                                style: theme.textTheme.labelMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                profile.inviteCode,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  letterSpacing: 3,
                                  fontWeight: FontWeight.bold,
                                  color: colors.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (controller.isAddingMemberBlocked)
                          FilledButton(
                            key: const Key('settings_open_plan_button'),
                            onPressed: onOpenPlan,
                            child: const Text('Подписка'),
                          )
                        else
                          FilledButton.tonalIcon(
                            onPressed: () =>
                                _copyInviteCode(context, profile.inviteCode),
                            icon: const Icon(Icons.copy_rounded, size: 18),
                            label: const Text('Скопировать'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 10),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.battery_saver_rounded),
                title: const Text('Экономный режим батареи'),
                subtitle: const Text(
                  'Снижает точность и частоту опроса GPS для экономии заряда',
                ),
                value: settings.batterySaverMode,
                onChanged: controller.setBatterySaverMode,
              ),
              if (controller.isSynced) ...[
                const Divider(height: 1),
                SwitchListTile(
                  key: const Key('notif_switch'),
                  title: const Text('Уведомления о сообщениях и звонках'),
                  subtitle: const Text(
                    'Всплывающее уведомление с именем и текстом, пока приложение работает',
                  ),
                  value: settings.notificationsEnabled,
                  onChanged: controller.setNotificationsEnabled,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const Key('keepalive_switch'),
                  title: const Text('Работать в фоне («Семья на связи»)'),
                  subtitle: Text(
                    controller.notifyStatus.isNotEmpty
                        ? controller.notifyStatus
                        : 'Постоянное тихое уведомление, чтобы телефон не усыплял приложение. Если приложение закрыть смахиванием или его выгрузит система, уведомлений не будет.',
                  ),
                  value: settings.keepAlive,
                  onChanged: controller.setKeepAlive,
                ),
              ],
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.text_increase_rounded),
                title: const Text('Простой режим (крупный шрифт)'),
                subtitle: const Text(
                  'Увеличивает размер шрифта для старших родственников',
                ),
                value: settings.seniorSimpleMode,
                onChanged: controller.setSeniorSimpleMode,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        AnimatedBuilder(
          animation: controller.alerts,
          builder: (context, _) => _RingtoneCard(alerts: controller.alerts),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.phone_locked_rounded, color: colors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Звонки на заблокированном экране',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Чтобы звонки приходили при выключенном экране, включите фоновую службу выше и разрешите работу без ограничений по батарее.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  key: const Key('battery_settings_button'),
                  onPressed: controller.alerts.openBatterySettings,
                  icon: const Icon(Icons.battery_charging_full_rounded),
                  label: const Text('Настройки батареи'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          color: colors.secondaryContainer.withValues(alpha: 0.45),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.info_outline_rounded, color: colors.primary),
                    const SizedBox(width: 8),
                    Text(
                      'О версии $appVersionLabel',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Это первоначальный локальный прототип (MVP) без облачной синхронизации между разными телефонами. '
                  'Сообщения чата, геозоны и настройки сохраняются локально на этом устройстве. '
                  'Участники на карте с пометкой «демо» — тестовые.',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: controller.leaveFamily,
          icon: const Icon(Icons.logout_rounded),
          label: const Text('Выйти из семьи (вернуться к выбору)'),
        ),
      ],
    );
  }
}

/// Выбор мелодии входящего звонка.
class _RingtoneCard extends StatelessWidget {
  const _RingtoneCard({required this.alerts});

  final CallAlertService alerts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.music_note_rounded, color: colors.primary),
                const SizedBox(width: 8),
                Text(
                  'Мелодия звонка',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              alerts.ringtoneTitle,
              key: const Key('ringtone_title'),
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  key: const Key('ringtone_pick_system'),
                  onPressed: alerts.pickSystemRingtone,
                  icon: const Icon(Icons.library_music_rounded, size: 18),
                  label: const Text('Из мелодий'),
                ),
                FilledButton.tonalIcon(
                  key: const Key('ringtone_pick_file'),
                  onPressed: alerts.pickAudioFile,
                  icon: const Icon(Icons.audio_file_rounded, size: 18),
                  label: const Text('Свой файл (MP3)'),
                ),
                OutlinedButton.icon(
                  key: const Key('ringtone_preview'),
                  onPressed: alerts.previewing
                      ? alerts.stopPreview
                      : alerts.previewRingtone,
                  icon: Icon(
                    alerts.previewing
                        ? Icons.stop_rounded
                        : Icons.play_arrow_rounded,
                    size: 18,
                  ),
                  label: Text(alerts.previewing ? 'Стоп' : 'Прослушать'),
                ),
                if (alerts.hasCustomRingtone)
                  TextButton(
                    key: const Key('ringtone_reset'),
                    onPressed: alerts.resetRingtone,
                    child: const Text('По умолчанию'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
