import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/family_models.dart';
import '../state/family_controller.dart';
import 'call_palette.dart';
import 'member_avatar.dart';

class MapTab extends StatefulWidget {
  const MapTab({
    super.key,
    required this.controller,
    this.fullscreen = false,
    this.onToggleFullscreen,
  });

  final FamilyController controller;

  /// Карта развёрнута на весь экран (шапка и нижняя навигация скрыты).
  final bool fullscreen;

  /// Нажатие на кнопку разворота/сворачивания. Если null, кнопка не показана.
  final VoidCallback? onToggleFullscreen;

  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab> {
  final MapController _mapController = MapController();
  bool _offlineStubMode = false;

  // Один и тот же элемент карты при переключении полного экрана, чтобы
  // не пересоздавать FlutterMap и сохранить положение камеры.
  final GlobalKey _mapSurfaceKey = GlobalKey(debugLabel: 'map_surface');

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

    final fullscreen = widget.fullscreen;

    final header = Padding(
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
              _offlineStubMode ? Icons.wifi_off_rounded : Icons.public_rounded,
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
    );

    final mapSurface = KeyedSubtree(
      key: _mapSurfaceKey,
      child: Padding(
        padding: fullscreen
            ? EdgeInsets.zero
            : const EdgeInsets.symmetric(horizontal: 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(fullscreen ? 0 : 16),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _offlineStubMode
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
              if (widget.onToggleFullscreen != null)
                Positioned(
                  left: 8,
                  top: 8,
                  child: _ZoomButton(
                    key: const Key('map_fullscreen_toggle'),
                    icon: fullscreen
                        ? Icons.fullscreen_exit_rounded
                        : Icons.fullscreen_rounded,
                    tooltip: fullscreen ? 'Свернуть карту' : 'На весь экран',
                    onPressed: widget.onToggleFullscreen!,
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    final memberList = ListView.separated(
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
            leading: MemberAvatar(
              controller: controller,
              photoKey: m.isCurrentUser ? kMyPhotoKey : m.id,
              name: m.name,
              editable: !m.isDemo,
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
                  FamilyCallButton(
                    buttonKey: Key('call_${m.id}'),
                    video: false,
                    compact: true,
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final err = await controller.calls!.startCall(
                        m.id,
                        m.name,
                      );
                      if (err != null) {
                        messenger.showSnackBar(SnackBar(content: Text(err)));
                      }
                    },
                  ),
                  const SizedBox(width: 4),
                  FamilyCallButton(
                    buttonKey: Key('video_call_${m.id}'),
                    video: true,
                    compact: true,
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final err = await controller.calls!.startCall(
                        m.id,
                        m.name,
                        video: true,
                      );
                      if (err != null) {
                        messenger.showSnackBar(SnackBar(content: Text(err)));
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
    );

    return Column(
      children: [
        if (!fullscreen) header,
        Expanded(
          // Ключ слота: при скрытии шапки карта остаётся тем же элементом.
          key: const ValueKey('map_surface_slot'),
          flex: 5,
          child: mapSurface,
        ),
        if (!fullscreen) ...[
          const SizedBox(height: 8),
          Expanded(flex: 4, child: memberList),
        ],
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
