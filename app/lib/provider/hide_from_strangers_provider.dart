import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_isolates/isolate.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// Whether this device hides itself from non-favorite devices: it then neither
/// announces itself, nor answers announcements of other devices, nor scans
/// subnets. Favorites keep seeing it, because they probe the address they know.
final hideFromStrangersProvider = NotifierProvider<HideFromStrangersService, bool>(
  (ref) {
    return HideFromStrangersService(ref.read(persistenceProvider));
  },
  onChanged: (_, next, ref) {
    ref.redux(parentIsolateProvider).dispatch(IsolateDiscoverySetHiddenAction(hidden: next));
  },
);

class HideFromStrangersService extends PureNotifier<bool> {
  final PersistenceService _persistence;

  HideFromStrangersService(this._persistence);

  @override
  bool init() => _persistence.isHideFromStrangers();

  Future<void> setEnabled(bool value) async {
    state = value;
    await _persistence.setHideFromStrangers(value);
  }
}
