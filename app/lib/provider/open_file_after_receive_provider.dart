import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:refena_flutter/refena_flutter.dart';

final openFileAfterReceiveProvider = NotifierProvider<OpenFileAfterReceiveService, bool>(
  (ref) {
    return OpenFileAfterReceiveService(ref.read(persistenceProvider));
  },
);

class OpenFileAfterReceiveService extends PureNotifier<bool> {
  final PersistenceService _persistence;

  OpenFileAfterReceiveService(this._persistence);

  @override
  bool init() => _persistence.isOpenFileAfterReceive();

  Future<void> setEnabled(bool value) async {
    state = value;
    await _persistence.setOpenFileAfterReceive(value);
  }
}
