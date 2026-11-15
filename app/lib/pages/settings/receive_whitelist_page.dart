import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/receive_whitelist.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/receive_whitelist_provider.dart';
import 'package:localsend_app/util/ui/snackbar.dart';
import 'package:localsend_app/widget/responsive_list_view.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// Manages the auto-accept whitelist: senders listed here skip the
/// confirmation dialog, their files are saved immediately.
class ReceiveWhitelistPage extends StatefulWidget {
  const ReceiveWhitelistPage();

  @override
  State<ReceiveWhitelistPage> createState() => _ReceiveWhitelistPageState();
}

class _ReceiveWhitelistPageState extends State<ReceiveWhitelistPage> with Refena {
  final _valueController = TextEditingController();
  final _aliasController = TextEditingController();
  ReceiveWhitelistEntryType _manualType = ReceiveWhitelistEntryType.fingerprint;

  @override
  void dispose() {
    _valueController.dispose();
    _aliasController.dispose();
    super.dispose();
  }

  Future<void> _add(ReceiveWhitelistEntry entry) async {
    await ref.redux(receiveWhitelistProvider).dispatchAsync(AddReceiveWhitelistEntryAction(entry));
    if (mounted) {
      context.showSnackBar(t.receiveWhitelist.addedSnack(name: entry.displayName));
    }
  }

  Future<void> _remove(ReceiveWhitelistEntry entry) async {
    await ref.redux(receiveWhitelistProvider).dispatchAsync(RemoveReceiveWhitelistEntryAction(type: entry.type, value: entry.value));
    if (mounted) {
      context.showSnackBar(t.receiveWhitelist.removedSnack(name: entry.displayName));
    }
  }

  Future<void> _addManual() async {
    final value = _valueController.text.trim();
    if (value.isEmpty) {
      context.showSnackBar(t.receiveWhitelist.pleaseInput);
      return;
    }
    if (_manualType == ReceiveWhitelistEntryType.ip && !_looksLikeIp(value)) {
      context.showSnackBar(t.receiveWhitelist.invalidIp);
      return;
    }
    final alias = _aliasController.text.trim();
    final entry = _manualType == ReceiveWhitelistEntryType.ip
        ? ReceiveWhitelistEntry.ip(ip: value, alias: alias)
        : ReceiveWhitelistEntry.fingerprint(fingerprint: value, alias: alias);
    await _add(entry);
    _valueController.clear();
    _aliasController.clear();
  }

  Future<void> _addDevice(Device device) async {
    final whitelist = ref.read(receiveWhitelistProvider);
    final options = <(String, ReceiveWhitelistEntryType)>[
      if (device.fingerprint.isNotEmpty) (t.receiveWhitelist.addViaFingerprint, ReceiveWhitelistEntryType.fingerprint),
      if (device.ip != null && device.ip!.isNotEmpty) (t.receiveWhitelist.addViaIp, ReceiveWhitelistEntryType.ip),
    ];

    final choice = await showDialog<ReceiveWhitelistEntryType>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(t.receiveWhitelist.addDialogTitle(alias: device.alias)),
        children: [
          for (final option in options)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(option.$2),
              child: Text(option.$1),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(null),
            child: Text(t.general.cancel),
          ),
        ],
      ),
    );

    if (choice == null) {
      return;
    }

    if (whitelist.contains(
      fingerprint: choice == ReceiveWhitelistEntryType.fingerprint ? device.fingerprint : null,
      ip: choice == ReceiveWhitelistEntryType.ip ? device.ip : null,
    )) {
      if (mounted) {
        context.showSnackBar(t.receiveWhitelist.alreadyInWhitelist);
      }
      return;
    }

    final entry = choice == ReceiveWhitelistEntryType.ip
        ? ReceiveWhitelistEntry.ip(ip: device.ip!, alias: device.alias)
        : ReceiveWhitelistEntry.fingerprint(fingerprint: device.fingerprint, alias: device.alias);
    await _add(entry);
  }

  @override
  Widget build(BuildContext context) {
    final whitelist = ref.watch(receiveWhitelistProvider);
    final nearbyDevices = ref.watch(nearbyDevicesProvider).allDevices.values.toList()
      ..sort((a, b) => a.alias.toLowerCase().compareTo(b.alias.toLowerCase()));

    return Scaffold(
      appBar: AppBar(title: Text(t.receiveWhitelist.title)),
      body: ResponsiveListView(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 20),
        children: [
          _card(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t.receiveWhitelist.enableToggleTitle),
                subtitle: Text(
                  t.receiveWhitelist.enableToggleSubtitle,
                  style: const TextStyle(color: Colors.red),
                ),
                value: whitelist.enabled,
                onChanged: (value) async {
                  await ref.redux(receiveWhitelistProvider).dispatchAsync(SetReceiveWhitelistEnabledAction(value));
                },
              ),
              const Divider(),
              Text(
                whitelist.entries.isEmpty ? t.receiveWhitelist.statusEmpty : t.receiveWhitelist.statusCount(n: whitelist.entries.length),
                style: const TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 8),
            ],
          ),
          const SizedBox(height: 15),
          _card(
            children: [
              Text(t.receiveWhitelist.nearbySection, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 5),
              if (nearbyDevices.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(t.receiveWhitelist.nearbyEmpty, style: const TextStyle(color: Colors.grey)),
                )
              else
                for (final device in nearbyDevices)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(device.deviceType == DeviceType.mobile ? Icons.phone_android : Icons.computer),
                    title: Text(device.alias),
                    subtitle: Text(
                      [
                        if (device.ip != null) device.ip!,
                        if (device.fingerprint.isNotEmpty) t.receiveWhitelist.fingerprintShort(fp: _shortFingerprint(device.fingerprint)),
                      ].join(' · '),
                      style: const TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                    trailing: IconButton(
                      tooltip: t.receiveWhitelist.addTooltip,
                      icon: const Icon(Icons.playlist_add),
                      onPressed: () async => await _addDevice(device),
                    ),
                  ),
            ],
          ),
          const SizedBox(height: 15),
          _card(
            children: [
              Text(t.receiveWhitelist.manualSection, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 10),
              SegmentedButton<ReceiveWhitelistEntryType>(
                segments: [
                  ButtonSegment(
                    value: ReceiveWhitelistEntryType.fingerprint,
                    label: Text(t.receiveWhitelist.typeFingerprint),
                    icon: const Icon(Icons.fingerprint),
                  ),
                  const ButtonSegment(value: ReceiveWhitelistEntryType.ip, label: Text('IP'), icon: Icon(Icons.lan)),
                ],
                selected: {_manualType},
                onSelectionChanged: (value) => setState(() => _manualType = value.first),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _valueController,
                decoration: InputDecoration(
                  labelText: _manualType == ReceiveWhitelistEntryType.fingerprint
                      ? t.receiveWhitelist.manualFingerprintLabel
                      : t.receiveWhitelist.manualIpLabel,
                  helperText: _manualType == ReceiveWhitelistEntryType.fingerprint
                      ? t.receiveWhitelist.manualFingerprintHelper
                      : t.receiveWhitelist.manualIpHelper,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _aliasController,
                decoration: InputDecoration(labelText: t.receiveWhitelist.manualAliasLabel),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: _addManual,
                  icon: const Icon(Icons.add),
                  label: Text(t.general.add),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          _card(
            children: [
              Text(t.receiveWhitelist.entriesSection, style: Theme.of(context).textTheme.titleMedium),
              if (whitelist.entries.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(t.receiveWhitelist.entriesEmpty, style: const TextStyle(color: Colors.grey)),
                )
              else
                for (final entry in whitelist.entries)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(entry.type == ReceiveWhitelistEntryType.ip ? Icons.lan : Icons.fingerprint),
                    title: Text(entry.displayName),
                    subtitle: Text(
                      '${entry.typeLabel} · ${_shortFingerprint(entry.value)}',
                      style: const TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                    trailing: IconButton(
                      tooltip: t.receiveWhitelist.removeTooltip,
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async => await _remove(entry),
                    ),
                  ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            t.receiveWhitelist.matchRuleNote,
            style: const TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _card({required List<Widget> children}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }
}

bool _looksLikeIp(String value) {
  final v4 = RegExp(r'^((25[0-5]|2[0-4]\d|[01]?\d\d?)\.){3}(25[0-5]|2[0-4]\d|[01]?\d\d?)$');
  if (v4.hasMatch(value)) {
    return true;
  }
  // Relaxed IPv6 check: hex groups separated by colons.
  final v6 = RegExp(r'^[0-9a-fA-F:]+$');
  return value.contains(':') && v6.hasMatch(value);
}

String _shortFingerprint(String value) {
  final clean = value.replaceAllMapped(RegExp(r'[:\-/]'), (_) => '');
  if (clean.length <= 16) {
    return value;
  }
  return '${clean.substring(0, 8)}…${clean.substring(clean.length - 8)}';
}
