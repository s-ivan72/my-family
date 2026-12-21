import 'package:material_ui/material_ui.dart';

/// Единая высококонтрастная палитра кнопок звонка и экрана звонка.
/// Иконки на цветных кнопках ВСЕГДА чисто белые (Material 3 сам не перекрашивает).
class CallPalette {
  CallPalette._();

  /// Голосовой звонок / «Принять» — глубокий изумруд.
  static const Color voice = Color(0xFF1F8A5B);

  /// Видеозвонок — благородный терракотово-коралловый.
  static const Color video = Color(0xFFD96B43);

  /// «Сбросить» / «Завершить» — рубин.
  static const Color hangup = Color(0xFFC93B3B);

  static const Color icon = Colors.white;

  // Экран звонка.
  static const Color bgTop = Color(0xFF131E3A);
  static const Color bgMid = Color(0xFF1E3264);
  static const Color bgBottom = Color(0xFF162242);

  /// Полупрозрачный «стеклянный» круг и его окантовка.
  static const Color glass = Color(0x33FFFFFF);
  static const Color glassBorder = Color(0x55FFFFFF);

  /// Тёмно-синяя иконка на белом (активное состояние).
  static const Color activeIcon = Color(0xFF16254C);
}

/// Круглая кнопка «позвонить» / «видеозвонок» для списков (Контакты, Вызовы, Карта).
/// Белая иконка на изумрудном (голос) или терракотовом (видео) фоне.
class FamilyCallButton extends StatelessWidget {
  const FamilyCallButton({
    super.key,
    this.buttonKey,
    required this.video,
    required this.onPressed,
    this.tooltip,
    this.compact = false,
  });

  final Key? buttonKey;
  final bool video;
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final bg = video ? CallPalette.video : CallPalette.voice;
    return IconButton(
      key: buttonKey,
      tooltip: tooltip ?? (video ? 'Видеозвонок' : 'Позвонить'),
      visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
      style: IconButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: CallPalette.icon,
        disabledBackgroundColor: bg.withValues(alpha: 0.35),
        disabledForegroundColor: Colors.white70,
      ),
      icon: Icon(
        video ? Icons.videocam_rounded : Icons.call_rounded,
        color: CallPalette.icon,
      ),
      onPressed: onPressed,
    );
  }
}
