import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_rustore_pay/api/flutter_rustore_pay_client.dart';
import 'package:flutter_rustore_pay/model/product_type.dart';
import 'package:flutter_rustore_pay/model/purchase.dart';
import 'package:flutter_rustore_pay/model/ru_store_exception.dart';
import 'package:flutter_rustore_pay/model/sdk_theme.dart';
import 'package:flutter_rustore_pay/model/user_authorization_status.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Стабильные ID подписок для консоли RuStore (приложение ru.myfamily.app, ID 2063810582).
const String kFamilyMonthlyProductId = 'family_monthly';
const String kFamilyYearlyProductId = 'family_yearly';
const Set<String> kFamilySubscriptionProductIds = {
  kFamilyMonthlyProductId,
  kFamilyYearlyProductId,
};

const int kFamilyMonthlyPriceRub = 199;
const int kFamilyYearlyPriceRub = 1490;

enum SubCheckResult { unknown, active, inactive, unavailable }

/// Описание одной подписки, полученной из RuStore.
class SubscriptionPurchaseInfo {
  const SubscriptionPurchaseInfo({
    required this.productId,
    required this.isActive,
    this.expiresAt,
  });

  final String productId;
  final bool isActive;
  final DateTime? expiresAt;
}

/// Результат действия покупки или восстановления подписки.
class PurchaseActionResult {
  const PurchaseActionResult({
    required this.ok,
    required this.message,
  });

  final bool ok;
  final String message;
}

/// Абстракция над RuStore Pay SDK для тестируемости.
abstract class RuStorePayGateway {
  Future<bool> isRuStoreInstalled();
  Future<bool?> isUserAuthorized();
  Future<void> openRuStoreAuthorization();
  Future<List<SubscriptionPurchaseInfo>> getSubscriptionPurchases();
  Future<String> purchase(String productId);
}

/// Реальная реализация через flutter_rustore_pay.
class RuStorePayGatewayImpl implements RuStorePayGateway {
  const RuStorePayGatewayImpl();

  @override
  Future<bool> isRuStoreInstalled() =>
      RuStorePayClient.instance.ruStoreUtils.isRuStoreInstalled();

  @override
  Future<bool?> isUserAuthorized() async {
    final s = await RuStorePayClient.instance.userInteractor
        .getUserAuthorizationStatus()
        .timeout(const Duration(seconds: 20));
    if (s is Authorized) return true;
    if (s is Unauthorized) return false;
    return null;
  }

  @override
  Future<void> openRuStoreAuthorization() =>
      RuStorePayClient.instance.ruStoreUtils.openRuStoreAuthorization();

  @override
  Future<List<SubscriptionPurchaseInfo>> getSubscriptionPurchases() async {
    final list = await RuStorePayClient.instance.purchaseInteractor
        .getPurchases(productType: ProductType.subscription)
        .timeout(const Duration(seconds: 20));
    final out = <SubscriptionPurchaseInfo>[];
    for (final x in list) {
      if (x is! SubscriptionPurchase) continue;
      final st = x.status;
      final ok = st == SubscriptionPurchaseStatus.active ||
          (st == SubscriptionPurchaseStatus.paused && x.gracePeriodEnabled);
      out.add(
        SubscriptionPurchaseInfo(
          productId: x.productId,
          isActive: ok,
          expiresAt: DateTime.tryParse(x.expirationDate),
        ),
      );
    }
    return out;
  }

  @override
  Future<String> purchase(String productId) async {
    final res = await RuStorePayClient.instance.purchaseInteractor.purchase(
      productId,
      sdkTheme: SdkTheme.light,
    );
    return res.productId;
  }
}

/// Управление семейной подпиской через RuStore Pay.
class SubscriptionService extends ChangeNotifier {
  SubscriptionService({
    RuStorePayGateway? gateway,
    this.waitForReturn,
    DateTime Function()? clock,
  })  : _gateway = gateway ?? const RuStorePayGatewayImpl(),
        _clock = clock ?? DateTime.now;

  static final SubscriptionService instance = SubscriptionService();

  static const String _prefsKey = 'mf_subscription_state_v1';

  final RuStorePayGateway _gateway;
  final Future<bool> Function()? waitForReturn;
  final DateTime Function() _clock;

  bool _active = false;
  String? _productId;
  DateTime? _expiresAt;
  bool _started = false;
  bool _busy = false;
  SubCheckResult _lastCheckResult = SubCheckResult.unknown;
  String? _lastMessage;
  bool _lastMessageIsError = false;
  Object? _lastCheckError;
  Future<SubCheckResult>? _checking;

  /// Активна ли подписка (с учётом даты окончания + 1 сутки запаса на продление).
  bool get isActive {
    if (!_active) return false;
    final e = _expiresAt;
    if (e != null && _clock().isAfter(e.add(const Duration(days: 1)))) {
      return false;
    }
    return true;
  }

  String? get activeProductId => isActive ? _productId : null;
  DateTime? get expiresAt => isActive ? _expiresAt : null;
  bool get isBusy => _busy;
  SubCheckResult get lastCheckResult => _lastCheckResult;
  String? get lastMessage => _lastMessage;
  bool get lastMessageIsError => _lastMessageIsError;

  String get activePlanTitle {
    if (!isActive) return 'Бесплатный (до 2 участников)';
    switch (_productId) {
      case kFamilyYearlyProductId:
        return 'Семейный (год — 1 490 ₽/год)';
      case kFamilyMonthlyProductId:
        return 'Семейный (месяц — 199 ₽/мес)';
      default:
        return 'Семейный (активна)';
    }
  }

  void clearMessage() {
    if (_lastMessage == null) return;
    _lastMessage = null;
    _lastMessageIsError = false;
    notifyListeners();
  }

  void _setMessage(String text, {required bool isError}) {
    _lastMessage = text;
    _lastMessageIsError = isError;
    notifyListeners();
  }

  /// Запуск при старте приложения: читаем сохранённое состояние и обновляем из RuStore.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    await loadCache();
    unawaited(refresh());
  }

  Future<void> loadCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      _active = m['active'] == true;
      _productId = m['productId'] as String?;
      final e = m['expiresAt'] as String?;
      _expiresAt = e == null ? null : DateTime.tryParse(e);
      notifyListeners();
    } catch (_) {
      // Игнорируем повреждённый кеш — не открываем платный тариф.
    }
  }

  Future<void> _saveCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'active': _active,
          'productId': _productId,
          'expiresAt': _expiresAt?.toIso8601String(),
          'checkedAt': _clock().toIso8601String(),
        }),
      );
    } catch (_) {
      // Ошибка записи кеша не должна ломать приложение.
    }
  }

  Future<void> _set(bool active, String? productId, DateTime? expiresAt) async {
    final changed =
        active != _active || productId != _productId || expiresAt != _expiresAt;
    _active = active;
    _productId = productId;
    _expiresAt = expiresAt;
    await _saveCache();
    if (changed) notifyListeners();
  }

  Future<bool?> _installed() async {
    try {
      return await _gateway.isRuStoreInstalled();
    } catch (_) {
      return null;
    }
  }

  Future<bool?> _authStatus() async {
    try {
      return await _gateway.isUserAuthorized();
    } catch (_) {
      return null;
    }
  }

  Future<bool> _loginInRuStore() async {
    final waiter = waitForReturn == null ? _ReturnWaiter() : null;
    try {
      await _gateway.openRuStoreAuthorization();
    } catch (_) {
      waiter?.dispose();
      return false;
    }
    if (waitForReturn != null) {
      await waitForReturn!();
    } else {
      await waiter!.wait();
    }
    for (var i = 0; i < 4; i++) {
      final a = await _authStatus();
      if (a == true) return true;
      if (a == null) return false;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return false;
  }

  /// Проверка подписки в RuStore. Если RuStore недоступен, сохранённое состояние не меняется
  /// (и платный тариф не открывается, если ранее подписки не было).
  Future<SubCheckResult> refresh() {
    return _checking ??= _refresh().whenComplete(() => _checking = null);
  }

  Future<SubCheckResult> _refresh() async {
    _lastCheckError = null;
    try {
      final installed = await _gateway.isRuStoreInstalled();
      if (!installed) {
        _lastCheckResult = SubCheckResult.unavailable;
        notifyListeners();
        return SubCheckResult.unavailable;
      }
      final list = await _gateway.getSubscriptionPurchases();
      String? pid;
      DateTime? exp;
      for (final x in list) {
        if (!kFamilySubscriptionProductIds.contains(x.productId)) continue;
        if (!x.isActive) continue;
        pid = x.productId;
        final e = x.expiresAt;
        if (e != null && (exp == null || e.isAfter(exp))) exp = e;
        exp ??= e;
      }
      await _set(pid != null, pid, exp);
      _lastCheckResult =
          pid != null ? SubCheckResult.active : SubCheckResult.inactive;
      notifyListeners();
      return _lastCheckResult;
    } catch (e) {
      _lastCheckError = e;
      _lastCheckResult = SubCheckResult.unavailable;
      notifyListeners();
      return SubCheckResult.unavailable;
    }
  }

  static const String _notLoggedIn =
      'Вход в аккаунт RuStore не выполнен. Откройте RuStore, войдите в аккаунт, '
      'вернитесь в «Мою семью» и попробуйте снова.';

  static const String _notLoggedInRestore =
      'Вход в аккаунт RuStore не выполнен, поэтому проверить подписку нельзя. '
      'Войдите в аккаунт в приложении RuStore и нажмите «Проверить подписку» ещё раз.';

  static const String _notInstalledBuy =
      'RuStore не установлен на этом устройстве. Оплата подписки работает только через приложение RuStore.';

  static const String _notInstalledRestore =
      'RuStore не установлен на этом устройстве, поэтому проверить подписку сейчас нельзя.';

  /// Покупка выбранной подписки (family_monthly или family_yearly).
  Future<PurchaseActionResult> buy(String productId) async {
    if (_busy) {
      return const PurchaseActionResult(
        ok: false,
        message: 'Подождите, выполняется предыдущая операция...',
      );
    }
    _busy = true;
    notifyListeners();
    try {
      final result = await _buyInternal(productId);
      _setMessage(result.message, isError: !result.ok);
      return result;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<PurchaseActionResult> _buyInternal(String productId) async {
    var loginTried = false;
    try {
      final installed = await _installed();
      if (installed == false) {
        return const PurchaseActionResult(ok: false, message: _notInstalledBuy);
      }
      final auth = await _authStatus();
      if (auth == false) {
        loginTried = true;
        final ok = await _loginInRuStore();
        if (!ok) {
          return const PurchaseActionResult(ok: false, message: _notLoggedIn);
        }
      }
      try {
        return await _purchase(productId);
      } on RuStoreUserUnauthorizedException {
        if (loginTried) {
          return const PurchaseActionResult(ok: false, message: _notLoggedIn);
        }
        loginTried = true;
        final ok = await _loginInRuStore();
        if (!ok) {
          return const PurchaseActionResult(ok: false, message: _notLoggedIn);
        }
        try {
          return await _purchase(productId);
        } on RuStoreUserUnauthorizedException {
          return const PurchaseActionResult(ok: false, message: _notLoggedIn);
        }
      }
    } on RuStorePurchaseCancelledException {
      return const PurchaseActionResult(
        ok: false,
        message: 'Оплата отменена.',
      );
    } on RuStoreProductPurchaseException {
      await refresh();
      if (isActive) {
        return const PurchaseActionResult(
          ok: true,
          message: 'Подписка уже оформлена. Ограничение на участников снято.',
        );
      }
      return const PurchaseActionResult(
        ok: false,
        message:
            'Оплата не прошла. Попробуйте ещё раз или выберите другой способ оплаты в RuStore.',
      );
    } catch (e) {
      return PurchaseActionResult(ok: false, message: describePayError(e));
    }
  }

  Future<PurchaseActionResult> _purchase(String productId) async {
    final purchasedId = await _gateway.purchase(productId);
    final check = await refresh();
    if (isActive) {
      return const PurchaseActionResult(
        ok: true,
        message: 'Семейная подписка оформлена! Теперь можно приглашать близких без ограничений.',
      );
    }
    if (check == SubCheckResult.unavailable) {
      await _set(true, purchasedId, null);
      return const PurchaseActionResult(
        ok: true,
        message: 'Семейная подписка оформлена! Теперь можно приглашать близких без ограничений.',
      );
    }
    return const PurchaseActionResult(
      ok: false,
      message:
          'Оплата завершена, но активная подписка пока не появилась. Нажмите «Проверить подписку» через минуту.',
    );
  }

  /// Проверка / восстановление уже купленной подписки в RuStore.
  Future<PurchaseActionResult> restore() async {
    if (_busy) {
      return const PurchaseActionResult(
        ok: false,
        message: 'Подождите, выполняется предыдущая операция...',
      );
    }
    _busy = true;
    notifyListeners();
    try {
      final result = await _restoreInternal();
      _setMessage(result.message, isError: !result.ok);
      return result;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<PurchaseActionResult> _restoreInternal() async {
    final installed = await _installed();
    if (installed == false) {
      return const PurchaseActionResult(
        ok: false,
        message: _notInstalledRestore,
      );
    }
    var loginTried = false;
    final auth = await _authStatus();
    if (auth == false) {
      loginTried = true;
      final ok = await _loginInRuStore();
      if (!ok) {
        return const PurchaseActionResult(
          ok: false,
          message: _notLoggedInRestore,
        );
      }
    }
    var r = await refresh();
    if (r == SubCheckResult.unavailable &&
        _lastCheckError is RuStoreUserUnauthorizedException &&
        !loginTried) {
      loginTried = true;
      final ok = await _loginInRuStore();
      if (!ok) {
        return const PurchaseActionResult(
          ok: false,
          message: _notLoggedInRestore,
        );
      }
      r = await refresh();
    }
    switch (r) {
      case SubCheckResult.active:
        return const PurchaseActionResult(
          ok: true,
          message: 'Подписка найдена и активна. Ограничение на участников снято.',
        );
      case SubCheckResult.inactive:
        return const PurchaseActionResult(
          ok: false,
          message:
              'Активная подписка не найдена. Если вы оформляли её с другого аккаунта RuStore, войдите в него в RuStore.',
        );
      case SubCheckResult.unavailable:
      case SubCheckResult.unknown:
        if (_lastCheckError is RuStoreUserUnauthorizedException) {
          return const PurchaseActionResult(
            ok: false,
            message: _notLoggedInRestore,
          );
        }
        return PurchaseActionResult(
          ok: isActive,
          message: isActive
              ? 'Сейчас не удалось связаться с RuStore. Ранее подтверждённая подписка продолжает действовать.'
              : 'Сейчас не удалось связаться с RuStore Pay. Проверьте интернет и установлен ли RuStore, и попробуйте позже.',
        );
    }
  }
}

class _ReturnWaiter with WidgetsBindingObserver {
  _ReturnWaiter() {
    WidgetsBinding.instance.addObserver(this);
  }

  final Completer<bool> _done = Completer<bool>();
  bool _left = false;
  bool _disposed = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _left = true;
    }
    if (state == AppLifecycleState.resumed && _left && !_done.isCompleted) {
      _done.complete(true);
    }
  }

  Future<bool> wait() async {
    try {
      unawaited(
        Future<void>.delayed(const Duration(seconds: 6)).then((_) {
          if (!_left && !_done.isCompleted) _done.complete(false);
        }),
      );
      final back = await _done.future
          .timeout(const Duration(minutes: 10), onTimeout: () => _left);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      return back;
    } finally {
      dispose();
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
  }
}

/// Понятное сообщение об ошибке RuStore Pay на русском.
String describePayError(Object e) {
  if (e is RuStoreNotInstalledException) {
    return 'На этом устройстве не установлен RuStore. Оплата подписки работает только через RuStore.';
  }
  if (e is RuStoreOutdatedException) {
    return 'Версия RuStore устарела. Обновите RuStore и попробуйте снова.';
  }
  if (e is RuStoreUserUnauthorizedException) {
    return 'Вы не вошли в аккаунт RuStore. Откройте RuStore, войдите в аккаунт и попробуйте снова.';
  }
  if (e is RuStorePaymentNetworkException) {
    return 'Нет связи с RuStore. Проверьте интернет и попробуйте снова.';
  }
  if (e is RuStoreApplicationBannedException ||
      e is RuStoreUserBannedException) {
    return 'Оплата в RuStore сейчас недоступна для этого приложения или аккаунта.';
  }
  if (e is RuStorePaySignatureException) {
    return 'RuStore не принял подпись приложения. Установите официальную сборку из RuStore.';
  }
  if (e is RuStorePayInvalidConsoleAppId) {
    return 'RuStore не нашёл приложение. Проверьте настройки консоли RuStore.';
  }
  if (e is ApplicationSchemeWasNotProvided) {
    return 'Не настроена схема возврата после оплаты. Обратитесь к разработчику.';
  }
  return 'Оплата через RuStore Pay сейчас недоступна. Проверьте, установлен ли RuStore и есть ли интернет, и попробуйте позже.';
}
