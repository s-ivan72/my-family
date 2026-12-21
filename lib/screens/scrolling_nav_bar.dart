import 'package:material_ui/material_ui.dart';

class NavBarItem {
  const NavBarItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.badgeCount = 0,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final int badgeCount;
}

/// Нижняя панель с горизонтальной прокруткой: на узких экранах (360 dp) видно 5 с половиной вкладок,
/// остальные пролистываются, подписи не обрезаются. На широких экранах все вкладки видны сразу.
class ScrollingNavBar extends StatefulWidget {
  const ScrollingNavBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<NavBarItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  State<ScrollingNavBar> createState() => _ScrollingNavBarState();
}

class _ScrollingNavBarState extends State<ScrollingNavBar> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  double _itemWidth(double w) {
    final n = widget.items.length;
    return w / n >= 80 ? w / n : w / 5.5;
  }

  @override
  void didUpdateWidget(ScrollingNavBar old) {
    super.didUpdateWidget(old);
    if (old.selectedIndex != widget.selectedIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        final w = MediaQuery.of(context).size.width;
        final iw = _itemWidth(w);
        final target = (widget.selectedIndex * iw - (w - iw) / 2).clamp(
          0.0,
          _scroll.position.maxScrollExtent,
        );
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final w = MediaQuery.of(context).size.width;
    final iw = _itemWidth(w);
    return Material(
      color: colors.surfaceContainer,
      elevation: 3,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 66,
          child: SingleChildScrollView(
            key: const Key('bottom_nav_scroll'),
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < widget.items.length; i++)
                  SizedBox(
                    width: iw,
                    child: _NavItemView(
                      item: widget.items[i],
                      selected: i == widget.selectedIndex,
                      onTap: () => widget.onSelected(i),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItemView extends StatelessWidget {
  const _NavItemView({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final NavBarItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fg = selected ? colors.onSecondaryContainer : colors.onSurfaceVariant;
    Widget icon = Icon(selected ? item.selectedIcon : item.icon, color: fg);
    if (item.badgeCount > 0) {
      icon = Badge(
        label: Text(item.badgeCount > 99 ? '99+' : '${item.badgeCount}'),
        child: icon,
      );
    }
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 52,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected
                    ? colors.secondaryContainer
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
              ),
              child: icon,
            ),
            const SizedBox(height: 3),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                item.label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.1,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  color: selected ? colors.onSurface : colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
