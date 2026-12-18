import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../notify/notify_channel.dart';

const inkflyGroupSessionId = 'inkfly:group';

bool isInkflyGroupTap(NotifyTap tap) =>
    tap.sessionId == inkflyGroupSessionId || (tap.sessionId == 'inkfly' && tap.kind == 'inkfly');

final inkflyGroupPresenceProvider = Provider<InkflyGroupPresence>((ref) => InkflyGroupPresence());

class InkflyGroupPresence {
  ModalRoute<dynamic>? route;

  bool get isViewing {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return route?.isCurrent == true &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed || lifecycle == AppLifecycleState.inactive);
  }
}

final inkflyNotificationsProvider = AsyncNotifierProvider<InkflyNotifications, bool>(InkflyNotifications.new);

class InkflyNotifications extends AsyncNotifier<bool> {
  static const _key = 'inkfly_group_notifications';

  @override
  Future<bool> build() async => (await SharedPreferences.getInstance()).getBool(_key) ?? true;

  Future<void> setEnabled(bool enabled) async {
    state = AsyncData(enabled);
    await (await SharedPreferences.getInstance()).setBool(_key, enabled);
  }
}
// ~ Inkfly
