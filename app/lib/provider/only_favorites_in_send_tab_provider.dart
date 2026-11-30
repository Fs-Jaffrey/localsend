import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// Whether the send tab only lists favorite devices.
final onlyFavoritesInSendTabProvider = NotifierProvider<OnlyFavoritesInSendTabService, bool>(
  (ref) {
    return OnlyFavoritesInSendTabService(ref.read(persistenceProvider));
  },
);

class OnlyFavoritesInSendTabService extends PureNotifier<bool> {
  final PersistenceService _persistence;

  OnlyFavoritesInSendTabService(this._persistence);

  @override
  bool init() => _persistence.isOnlyFavoritesInSendTab();

  Future<void> setEnabled(bool value) async {
    state = value;
    await _persistence.setOnlyFavoritesInSendTab(value);
  }
}
