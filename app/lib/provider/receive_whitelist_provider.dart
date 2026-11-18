import 'package:localsend_app/model/persistence/receive_whitelist.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// Stores the auto-accept whitelist, keyed by device ID (TLS certificate
/// fingerprint). Legacy IP entries are read from storage but never matched.
///
/// Kept separate from the settings provider on purpose: it is a growing list
/// rather than a scalar setting, mirrors the favorites provider, and needs no
/// re-generation of `settings_state.mapper.dart`.
final receiveWhitelistProvider = ReduxProvider<ReceiveWhitelistService, ReceiveWhitelist>((ref) {
  return ReceiveWhitelistService(ref.read(persistenceProvider));
});

class ReceiveWhitelistService extends ReduxNotifier<ReceiveWhitelist> {
  final PersistenceService _persistence;

  ReceiveWhitelistService(this._persistence);

  @override
  ReceiveWhitelist init() => _persistence.getReceiveWhitelist();
}

/// Turns auto-accept on / off without touching the entries.
class SetReceiveWhitelistEnabledAction extends AsyncReduxAction<ReceiveWhitelistService, ReceiveWhitelist> {
  final bool enabled;

  SetReceiveWhitelistEnabledAction(this.enabled);

  @override
  Future<ReceiveWhitelist> reduce() async {
    final updated = state.copyWith(enabled: enabled);
    await notifier._persistence.setReceiveWhitelist(updated);
    return updated;
  }
}

/// Adds one entry. Duplicates (same type + value) are ignored.
class AddReceiveWhitelistEntryAction extends AsyncReduxAction<ReceiveWhitelistService, ReceiveWhitelist> {
  final ReceiveWhitelistEntry entry;

  AddReceiveWhitelistEntryAction(this.entry);

  @override
  Future<ReceiveWhitelist> reduce() async {
    if (state.entries.any((e) => e.type == entry.type && e.value.trim().toLowerCase() == entry.value.trim().toLowerCase())) {
      return state;
    }
    final updated = state.copyWith(
      entries: List<ReceiveWhitelistEntry>.unmodifiable([...state.entries, entry]),
    );
    await notifier._persistence.setReceiveWhitelist(updated);
    return updated;
  }
}

/// Removes every entry matching the given type + value.
class RemoveReceiveWhitelistEntryAction extends AsyncReduxAction<ReceiveWhitelistService, ReceiveWhitelist> {
  final ReceiveWhitelistEntryType type;
  final String value;

  RemoveReceiveWhitelistEntryAction({
    required this.type,
    required this.value,
  });

  @override
  Future<ReceiveWhitelist> reduce() async {
    final updated = state.copyWith(
      entries: List<ReceiveWhitelistEntry>.unmodifiable(
        state.entries.where((e) => !(e.type == type && e.value.trim().toLowerCase() == value.trim().toLowerCase())).toList(),
      ),
    );
    await notifier._persistence.setReceiveWhitelist(updated);
    return updated;
  }
}

/// Renames the alias of an entry.
class RenameReceiveWhitelistEntryAction extends AsyncReduxAction<ReceiveWhitelistService, ReceiveWhitelist> {
  final ReceiveWhitelistEntryType type;
  final String value;
  final String alias;

  RenameReceiveWhitelistEntryAction({
    required this.type,
    required this.value,
    required this.alias,
  });

  @override
  Future<ReceiveWhitelist> reduce() async {
    final updated = state.copyWith(
      entries: List<ReceiveWhitelistEntry>.unmodifiable(
        state.entries
            .map(
              (e) => e.type == type && e.value.trim().toLowerCase() == value.trim().toLowerCase() ? e.copyWith(alias: alias) : e,
            )
            .toList(),
      ),
    );
    await notifier._persistence.setReceiveWhitelist(updated);
    return updated;
  }
}
