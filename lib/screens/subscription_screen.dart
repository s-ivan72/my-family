import 'package:material_ui/material_ui.dart';

import '../services/subscription_service.dart';
import '../state/family_controller.dart';

/// Сколько реальных участников семьи можно держать бесплатно.
const int kFreeFamilyMemberLimit = 2;

const String kFreePlanName = 'Бесплатный (до 2 участников)';
const String kPaidPlanName = 'Семейный (3 и более участников)';

/// Достигнут ли предел бесплатного тарифа (в семье уже 2 или больше реальных человек).
bool isAtFreeLimit(int realMembers) => realMembers >= kFreeFamilyMemberLimit;

/// Превышен ли предел бесплатного тарифа (в семье 3 и больше реальных человек).
bool isOverFreeLimit(int realMembers) => realMembers > kFreeFamilyMemberLimit;

/// Можно ли добавить или пригласить нового реального участника семьи.
bool canAddFamilyMember({
  required int realMembers,
  required bool hasActiveSubscription,
}) => hasActiveSubscription || !isAtFreeLimit(realMembers);

extension FamilyPlanX on FamilyController {
  /// Реальные участники семьи (вы и подключённые к серверу), без демо-участников.
  int get realMemberCount => members.where((m) => !m.isDemo).length;

  /// Семья на сервере уже заполнила бесплатный тариф.
  bool get isFamilyAtFreeLimit => isSynced && isAtFreeLimit(realMemberCount);

  /// Добавление 3-го и следующих реальных участников закрыто, пока нет активной подписки.
  bool get isAddingMemberBlocked =>
      isSynced &&
      !canAddFamilyMember(
        realMembers: realMemberCount,
        hasActiveSubscription: hasActiveSubscription,
      );
}

String _formatDate(DateTime d) {
  final dd = d.day.toString().padLeft(2, '0');
  final mm = d.month.toString().padLeft(2, '0');
  return '$dd.$mm.${d.year}';
}

/// Экран «Семейная подписка»: статус тарифа, оплата через RuStore Pay (199 ₽/мес, 1 490 ₽/год)
/// и проверка уже купленной подписки.
class SubscriptionScreen extends StatelessWidget {
  SubscriptionScreen({
    super.key,
    required this.memberCount,
    SubscriptionService? subscriptions,
  }) : subscriptions = subscriptions ?? SubscriptionService.instance;

  final int memberCount;
  final SubscriptionService subscriptions;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: subscriptions,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        final active = subscriptions.isActive;
        final activePid = subscriptions.activeProductId;
        final expiresAt = subscriptions.expiresAt;
        final busy = subscriptions.isBusy;
        final feedback = subscriptions.lastMessage;
        final feedbackIsError = subscriptions.lastMessageIsError;
        final over = isOverFreeLimit(memberCount);
        final progress = (memberCount / kFreeFamilyMemberLimit).clamp(0.0, 1.0);

        Widget feature(String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.check_circle_rounded,
                  size: 18,
                  color: Color(0xFF2B50AA),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(text)),
            ],
          ),
        );

        final list = ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              key: const Key('subscription_header'),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: active
                      ? const [
                          Color(0xFF1B7A4E),
                          Color(0xFF2B50AA),
                          Color(0xFF5B6FC9),
                        ]
                      : const [
                          Color(0xFF2B50AA),
                          Color(0xFF5B6FC9),
                          Color(0xFFE87A5D),
                        ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Семейная подписка',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (active)
                        Container(
                          key: const Key('subscription_active_badge'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            'Активна',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Текущий тариф',
                    style: TextStyle(color: Colors.white70),
                  ),
                  Text(
                    subscriptions.activePlanTitle,
                    key: const Key('subscription_status'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (active && expiresAt != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Действует до ${_formatDate(expiresAt)}',
                      key: const Key('subscription_expires'),
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    active
                        ? 'В семье сейчас: $memberCount (без ограничений)'
                        : 'В семье сейчас: $memberCount из $kFreeFamilyMemberLimit',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (!active) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 8,
                        color: Colors.white,
                        backgroundColor: Colors.white24,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (feedback != null)
              Card(
                key: const Key('subscription_feedback'),
                margin: const EdgeInsets.only(top: 12),
                color: feedbackIsError
                    ? const Color(0xFFFFF1EC)
                    : const Color(0xFFE9F7EF),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        feedbackIsError
                            ? Icons.error_outline_rounded
                            : Icons.check_circle_outline_rounded,
                        color: feedbackIsError
                            ? const Color(0xFFB33A1D)
                            : const Color(0xFF1B7A4E),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          feedback,
                          style: TextStyle(
                            color: feedbackIsError
                                ? const Color(0xFF6B2A16)
                                : const Color(0xFF145334),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (!active && over)
              Card(
                margin: const EdgeInsets.only(top: 12),
                color: const Color(0xFFFFF1EC),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    'В вашей семье уже больше $kFreeFamilyMemberLimit участников. '
                    'Чтобы приглашать новых близких, оформите семейную подписку.',
                  ),
                ),
              ),
            Card(
              key: const Key('plan_monthly_card'),
              margin: const EdgeInsets.only(top: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Подписка на месяц',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Text(
                          '$kFamilyMonthlyPriceRub ₽ / мес',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colors.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Для семьи от 3 участников. Продление раз в месяц через RuStore Pay, отмена в любой момент.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const Key('buy_monthly_button'),
                        onPressed:
                            busy || (active && activePid == kFamilyMonthlyProductId)
                            ? null
                            : () => subscriptions.buy(kFamilyMonthlyProductId),
                        child: Text(
                          active && activePid == kFamilyMonthlyProductId
                              ? 'Текущий тариф'
                              : 'Оформить за $kFamilyMonthlyPriceRub ₽/мес',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Card(
              key: const Key('plan_yearly_card'),
              margin: const EdgeInsets.only(top: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Подписка на год',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colors.secondaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'Выгода 37%',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colors.onSecondaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '1 490 ₽ / год (≈ 124 ₽ в месяц)',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Самый выгодный вариант для всей семьи. Оплата раз в год через RuStore Pay.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const Key('buy_yearly_button'),
                        onPressed:
                            busy || (active && activePid == kFamilyYearlyProductId)
                            ? null
                            : () => subscriptions.buy(kFamilyYearlyProductId),
                        child: Text(
                          active && activePid == kFamilyYearlyProductId
                              ? 'Текущий тариф'
                              : 'Оформить за 1 490 ₽/год',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: OutlinedButton.icon(
                key: const Key('restore_subscription_button'),
                onPressed: busy ? null : () => subscriptions.restore(),
                icon: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded),
                label: const Text('Проверить уже купленную подписку'),
              ),
            ),
            Card(
              margin: const EdgeInsets.only(top: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Бесплатно для 2 участников',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    feature('Карта семьи с координатами и зарядом батареи'),
                    feature('Семейный чат и голосовые сообщения'),
                    feature('Голосовые и видеозвонки внутри семьи'),
                    feature('Геозоны и кнопка SOS'),
                  ],
                ),
              ),
            ),
            Card(
              margin: const EdgeInsets.only(top: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kPaidPlanName,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    feature('Неограниченное число близких в одной семье'),
                    feature('Все функции карты, чата и звонков для всей семьи'),
                    const SizedBox(height: 8),
                    Text(
                      'Оплата и управление подпиской работают через RuStore Pay.',
                      key: const Key('subscription_notice'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
        return Column(
          children: [
            Expanded(child: list),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    key: const Key('subscription_ok'),
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: const Text('Закрыть'),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
