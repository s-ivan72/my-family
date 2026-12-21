import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/family_models.dart';
import '../state/family_controller.dart';

class MapTab extends StatefulWidget {
  const MapTab({super.key, required this.controller});

  final FamilyController controller;

  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab> {
  final MapController _mapController = MapController();
  bool _offlineStubMode = false;

  void _zoomBy(double delta) {
    final camera = _mapController.camera;
    final target = (camera.zoom + delta).clamp(2.0, 19.0);
    _mapController.move(camera.center, target);
  }

  void _focusMember(FamilyMember member) {
    if (_offlineStubMode || !member.hasLocation) return;
    _mapController.move(LatLng(member.latitude, member.longitude), 15);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final members = controller.members;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  controller.locationStatus,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                selected: _offlineStubMode,
                label: Text(
                  _offlineStubMode
                      ? 'Без сети'
                      : controller.settings.mapLayer.title,
                ),
                avatar: Icon(
                  _offlineStubMode
                      ? Icons.wifi_off_rounded
                      : Icons.public_rounded,
                  size: 16,
                ),
                onSelected: (v) => setState(() => _offlineStubMode = v),
              ),
              const SizedBox(width: 6),
              IconButton.filledTonal(
                tooltip: 'Обновить GPS и батарею',
                onPressed: controller.isRefreshingDevice
                    ? null
                    : () => controller.refreshDeviceStatus(
                        requestLocationPermission: true,
                      ),
                icon: controller.isRefreshingDevice
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location_rounded),
              ),
            ],
          ),
        ),
        Expanded(
          flex: 5,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: _offlineStubMode
                  ? _OfflineMapStub(members: members)
                  : Stack(
                      children: [
                        FlutterMap(
                          mapController: _mapController,
                          options: MapOptions(
                            initialCenter: LatLng(
                              controller.currentLat,
                              controller.currentLng,
                            ),
                            initialZoom: 14,
                            minZoom: 2,
                            maxZoom: 19,
                          ),
                          children: [
                            for (final url
                                in controller.settings.mapLayer.tileUrls)
                              TileLayer(
                                key: ValueKey(url),
                                urlTemplate: url,
                                subdomains:
                                    controller.settings.mapLayer.subdomains,
                                maxNativeZoom:
                                    controller.settings.mapLayer.maxNativeZoom,
                                userAgentPackageName: 'ru.myfamily.app',
                              ),
                            MarkerLayer(
                              markers: members.where((m) => m.hasLocation).map((
                                m,
                              ) {
                                final markerColor = m.isCurrentUser
                                    ? colors.primary
                                    : Colors.deepOrange;
                                return Marker(
                                  point: LatLng(m.latitude, m.longitude),
                                  width: 120,
                                  height: 64,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: markerColor,
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          boxShadow: const [
                                            BoxShadow(
                                              blurRadius: 4,
                                              color: Colors.black26,
                                            ),
                                          ],
                                        ),
                                        child: Text(
                                          m.name,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      Icon(
                                        Icons.location_on_rounded,
                                        color: markerColor,
                                        size: 28,
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                        Positioned(
                          right: 8,
                          top: 8,
                          child: PopupMenuButton<MapLayerType>(
                            key: const Key('map_layers_button'),
                            tooltip: 'Слои карты',
                            initialValue: controller.settings.mapLayer,
                            onSelected: controller.setMapLayer,
                            itemBuilder: (_) => [
                              for (final l in MapLayerType.values)
                                CheckedPopupMenuItem<MapLayerType>(
                                  value: l,
                                  checked: l == controller.settings.mapLayer,
                                  child: Text(l.title),
                                ),
                            ],
                            child: Material(
                              color: Colors.white,
                              elevation: 3,
                              shape: const CircleBorder(),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Icon(
                                  Icons.layers_rounded,
                                  color: colors.primary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 8,
                          bottom: 8,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _ZoomButton(
                                key: const Key('map_zoom_in'),
                                icon: Icons.add_rounded,
                                tooltip: 'Приблизить',
                                onPressed: () => _zoomBy(1),
                              ),
                              const SizedBox(height: 8),
                              _ZoomButton(
                                key: const Key('map_zoom_out'),
                                icon: Icons.remove_rounded,
                                tooltip: 'Отдалить',
                                onPressed: () => _zoomBy(-1),
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.88),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              controller.settings.mapLayer.attribution,
                              style: const TextStyle(fontSize: 10),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          flex: 4,
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            itemCount: members.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (context, index) {
              final m = members[index];
              final batteryText = m.batteryLevel != null
                  ? '${m.batteryLevel}%'
                  : 'н/д';
              final batteryColor = (m.batteryLevel ?? 100) <= 20
                  ? Colors.red
                  : colors.primary;

              return Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  onTap: () => _focusMember(m),
                  leading: CircleAvatar(
                    backgroundColor: m.isCurrentUser
                        ? colors.primaryContainer
                        : colors.tertiaryContainer,
                    child: Icon(
                      m.isCurrentUser
                          ? Icons.person_pin_circle_rounded
                          : Icons.face_rounded,
                      color: m.isCurrentUser
                          ? colors.onPrimaryContainer
                          : colors.onTertiaryContainer,
                    ),
                  ),
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(
                          m.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (m.isDemo) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: colors.secondaryContainer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'демо',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSecondaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  subtitle: Text(
                    !m.hasLocation
                        ? 'координаты пока не переданы'
                        : '${m.latitude.toStringAsFixed(4)}, ${m.longitude.toStringAsFixed(4)} • обновл. ${formatTimeHm(m.updatedAt)}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!m.isCurrentUser &&
                          !m.isDemo &&
                          controller.calls != null) ...[
                        IconButton.filledTonal(
                          key: Key('call_${m.id}'),
                          tooltip: 'Позвонить',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.call_rounded),
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            final err = await controller.calls!.startCall(
                              m.id,
                              m.name,
                            );
                            if (err != null) {
                              messenger.showSnackBar(
                                SnackBar(content: Text(err)),
                              );
                            }
                          },
                        ),
                        const SizedBox(width: 4),
                        IconButton.filled(
                          key: Key('video_call_${m.id}'),
                          tooltip: 'Видеозвонок',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.videocam_rounded),
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            final err = await controller.calls!.startCall(
                              m.id,
                              m.name,
                              video: true,
                            );
                            if (err != null) {
                              messenger.showSnackBar(
                                SnackBar(content: Text(err)),
                              );
                            }
                          },
                        ),
                      ],
                      const SizedBox(width: 6),
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.battery_std_rounded,
                            color: batteryColor,
                            size: 20,
                          ),
                          Text(
                            batteryText,
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: batteryColor,
                            ),
                          ),
                        ],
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

class _OfflineMapStub extends StatelessWidget {
  const _OfflineMapStub({required this.members});

  final List<FamilyMember> members;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      color: colors.surfaceContainerHighest,
      padding: const EdgeInsets.all(16),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.map_outlined, size: 48, color: colors.primary),
            const SizedBox(height: 10),
            Text(
              'Схематичный режим без интернета',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Тайлы OpenStreetMap отключены. Координаты и заряд ${members.length} участников доступны в списке ниже.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _ZoomButton extends StatelessWidget {
  const _ZoomButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 3,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, color: Theme.of(context).colorScheme.primary),
      ),
    );
  }
}
