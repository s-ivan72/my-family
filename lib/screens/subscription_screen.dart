import 'package:material_ui/material_ui.dart';

import '../state/family_controller.dart';

/// Сколько реальных участников семьи можно держать бесплатно.
const int kFreeFamilyMemberLimit = 2;

const String kFreePlanName = 'Бесплатный (до 2 участников)';
const String kPaidPlanName = 'Семейный (3 и более участников)';
const String kPaymentNotice =
    'Оплата через RuStore Pay подключается после публикации приложения в RuStore.';

/// Достигнут ли предел бесплатного тарифа (в семье уже 2 или больше человек).
bool isAtFreeLimit(int realMembers) => realMembers >= kFreeFamilyMemberLimit;

/// Превышен ли предел бесплатного тарифа (в семье 3 и больше человек).
bool isOverFreeLimit(int realMembers) => realMembers > kFreeFamilyMemberLimit;

extension FamilyPlanX on FamilyController {
  /// Реальные участники семьи (вы и подключённые к серверу), без демо-участников.
  int get realMemberCount => members.where((m) => !m.isDemo).length;

  /// Семья на сервере уже заполнила бесплатный тариф.
  bool get isFamilyAtFreeLimit => isSynced && isAtFreeLimit(realMemberCount);
}

/// Экран «Семейная подписка»: текущий тариф, лимит бесплатного тарифа и описание платного.
/// Кнопки оплаты здесь нет: оплата через RuStore Pay подключается после публикации.
class SubscriptionScreen extends StatelessWidget {
  const SubscriptionScreen({super.key, required this.memberCount});

  final int memberCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF2B50AA), Color(0xFF5B6FC9), Color(0xFFE87A5D)],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Семейная подписка',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Текущий тариф',
                style: TextStyle(color: Colors.white70),
              ),
              const Text(
                kFreePlanName,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'В семье сейчас: $memberCount из $kFreeFamilyMemberLimit',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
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
          ),
        ),
        if (over)
          Card(
            margin: const EdgeInsets.only(top: 12),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'В вашей семье больше $kFreeFamilyMemberLimit участников: это уже семейный тариф. $kPaymentNotice',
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
                  'Бесплатно для 2 участников',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                feature('Карта семьи с координатами и зарядом батареи'),
                feature('Семейный чат и голосовые сообщения'),
                feature('Голосовые звонки внутри семьи'),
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
                feature('Все функции карты, чата и звонков'),
                const SizedBox(height: 8),
                Text(
                  kPaymentNotice,
                  key: const Key('subscription_notice'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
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
              child: FilledButton(
                key: const Key('subscription_ok'),
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Понятно'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
