import 'package:material_ui/material_ui.dart';

import '../models/family_models.dart';
import '../state/family_controller.dart';

class ZonesTab extends StatelessWidget {
  const ZonesTab({super.key, required this.controller});

  final FamilyController controller;

  Future<void> _showAddZoneDialog(BuildContext context) async {
    final nameController = TextEditingController();
    var radius = 200.0;

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Новая геозона'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Название (например, Дача)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Радиус'),
                  Text(
                    '${radius.round()} м',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              Slider(
                value: radius,
                min: 50,
                max: 2000,
                divisions: 39,
                label: '${radius.round()} м',
                onChanged: (v) => setState(() => radius = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Добавить'),
            ),
          ],
        ),
      ),
    );

    if (result == true && nameController.text.trim().isNotEmpty) {
      await controller.addZone(
        name: nameController.text,
        radiusMeters: radius.round(),
      );
    }
    nameController.dispose();
  }

  Future<void> _runTestEvent(
    BuildContext context,
    GeofenceZone zone,
  ) async {
    await controller.triggerTestZoneEvent(zone, entered: true);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Событие по зоне «${zone.name}» записано в семейный чат'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final zones = controller.zones;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Геозоны (${zones.length})',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: () => _showAddZoneDialog(context),
                icon: const Icon(Icons.add_location_alt_rounded),
                label: const Text('Добавить'),
              ),
            ],
          ),
        ),
        Expanded(
          child: zones.isEmpty
              ? const Center(
                  child: Text('Геозон пока нет. Нажмите «Добавить».'),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  itemCount: zones.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final zone = zones[index];
                    return Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.radar_rounded,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        zone.name,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        'Радиус: ${zone.radiusMeters} м',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Удалить зону',
                                  onPressed: () =>
                                      controller.removeZone(zone.id),
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ],
                            ),
                            const Divider(height: 16),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Уведомления о приходе/уходе',
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ),
                                Switch(
                                  value: zone.notificationsEnabled,
                                  onChanged: (v) =>
                                      controller.toggleZoneNotifications(
                                    zone.id,
                                    v,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Align(
                              alignment: Alignment.centerRight,
                              child: OutlinedButton.icon(
                                onPressed: () => _runTestEvent(context, zone),
                                icon: const Icon(
                                  Icons.notifications_active_outlined,
                                  size: 18,
                                ),
                                label: const Text('Тест события в чат'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
