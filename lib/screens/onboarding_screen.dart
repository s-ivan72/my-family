import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../models/family_models.dart';
import '../services/cloud_service.dart';
import '../state/family_controller.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.controller});

  final FamilyController controller;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _userNameController = TextEditingController(text: 'Иван');
  final _familyNameController = TextEditingController(text: 'Наша семья');
  final _joinCodeController = TextEditingController();
  late String _generatedCode;
  bool _isJoinMode = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _generatedCode = generateInviteCode();
  }

  @override
  void dispose() {
    _userNameController.dispose();
    _familyNameController.dispose();
    _joinCodeController.dispose();
    super.dispose();
  }

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: _generatedCode));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Код $_generatedCode скопирован')));
  }

  void _showError(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 6)),
    );
  }

  Future<void> _submit() async {
    if (_busy) return;
    final userName = _userNameController.text.trim();
    if (userName.isEmpty) {
      _showError('Введите ваше имя');
      return;
    }
    if (_isJoinMode) {
      final code = _joinCodeController.text.trim().toUpperCase();
      if (code.length < 4) {
        _showError('Введите код приглашения (минимум 4 символа)');
        return;
      }
    }
    setState(() => _busy = true);
    try {
      if (_isJoinMode) {
        await widget.controller.joinByCode(
          code: _joinCodeController.text,
          userName: userName,
        );
      } else {
        await widget.controller.createFamily(
          familyName: _familyNameController.text,
          userName: userName,
          inviteCode: _generatedCode,
        );
      }
    } on CloudException catch (e) {
      _showError(e.message);
    } catch (_) {
      _showError(
        'Что-то пошло не так. Проверьте интернет и попробуйте ещё раз.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      Icons.family_restroom_rounded,
                      size: 32,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Моя семья',
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.secondaryContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            appVersionLabel,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onSecondaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Карта близких, геозоны, кнопка SOS и семейный чат в одном приложении.',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: false,
                    label: Text('Создать семью'),
                    icon: Icon(Icons.add_home_rounded),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('Войти по коду'),
                    icon: Icon(Icons.vpn_key_rounded),
                  ),
                ],
                selected: {_isJoinMode},
                onSelectionChanged: (s) =>
                    setState(() => _isJoinMode = s.first),
              ),
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _userNameController,
                        decoration: const InputDecoration(
                          labelText: 'Ваше имя',
                          prefixIcon: Icon(Icons.person_outline_rounded),
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (!_isJoinMode) ...[
                        TextField(
                          controller: _familyNameController,
                          decoration: const InputDecoration(
                            labelText: 'Название семьи',
                            prefixIcon: Icon(Icons.home_outlined),
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (widget.controller.cloud != null)
                          Text(
                            'Код приглашения для близких появится после создания семьи.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          )
                        else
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Код приглашения',
                                        style: theme.textTheme.labelMedium,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _generatedCode,
                                        style: theme.textTheme.headlineSmall
                                            ?.copyWith(
                                              letterSpacing: 3,
                                              fontWeight: FontWeight.bold,
                                              color: colors.primary,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Обновить код',
                                  onPressed: () => setState(
                                    () => _generatedCode = generateInviteCode(),
                                  ),
                                  icon: const Icon(Icons.refresh_rounded),
                                ),
                                IconButton.filledTonal(
                                  tooltip: 'Скопировать код',
                                  onPressed: _copyCode,
                                  icon: const Icon(
                                    Icons.copy_rounded,
                                    size: 18,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ] else ...[
                        TextField(
                          controller: _joinCodeController,
                          textCapitalization: TextCapitalization.characters,
                          maxLength: 8,
                          decoration: const InputDecoration(
                            labelText: 'Код-приглашение (6 символов)',
                            hintText: 'Например, DEMO72',
                            prefixIcon: Icon(Icons.pin_outlined),
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: _busy ? null : _submit,
                        icon: _busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                _isJoinMode
                                    ? Icons.login_rounded
                                    : Icons.check_circle_outline_rounded,
                              ),
                        label: Text(
                          _isJoinMode ? 'Войти в семью' : 'Создать семью',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () => widget.controller.enterDemoFamily(),
                icon: const Icon(Icons.flash_on_rounded),
                label: const Text('Посмотреть демо-семью (без регистрации)'),
              ),
              const SizedBox(height: 14),
              Text(
                widget.controller.cloud != null
                    ? 'Версия $appVersionLabel: семья, чат и координаты синхронизируются через интернет. «Демо-семья» — локальный режим без синхронизации.'
                    : 'Версия $appVersionLabel: сервер недоступен, работает локальный режим без синхронизации.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
