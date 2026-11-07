import 'package:flutter/material.dart';
import 'package:localsend_app/model/persistence/receive_whitelist.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/receive_whitelist_provider.dart';
import 'package:localsend_app/util/ui/snackbar.dart';
import 'package:localsend_app/widget/responsive_list_view.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// Manages the auto-accept whitelist: senders listed here skip the
/// confirmation dialog, their files are saved immediately.
///
/// Note: all texts are hard coded on purpose so that no i18n code generation
/// (`dart run slang`) is required for this fork. Replace them with `t.*` keys
/// if you plan to upstream the feature.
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
      context.showSnackBar('已加入白名单: ${entry.displayName}');
    }
  }

  Future<void> _remove(ReceiveWhitelistEntry entry) async {
    await ref
        .redux(receiveWhitelistProvider)
        .dispatchAsync(RemoveReceiveWhitelistEntryAction(type: entry.type, value: entry.value));
    if (mounted) {
      context.showSnackBar('已移除: ${entry.displayName}');
    }
  }

  Future<void> _addManual() async {
    final value = _valueController.text.trim();
    if (value.isEmpty) {
      context.showSnackBar('请输入指纹或 IP');
      return;
    }
    if (_manualType == ReceiveWhitelistEntryType.ip && !_looksLikeIp(value)) {
      context.showSnackBar('IP 格式不正确');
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
      if (device.fingerprint.isNotEmpty) ('按指纹加入（推荐，IP 变了也有效）', ReceiveWhitelistEntryType.fingerprint),
      if (device.ip != null && device.ip!.isNotEmpty) ('按 IP 加入（重装系统后仍有效）', ReceiveWhitelistEntryType.ip),
    ];

    final choice = await showDialog<ReceiveWhitelistEntryType>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('加入白名单: ${device.alias}'),
        children: [
          for (final option in options)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(option.$2),
              child: Text(option.$1),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(null),
            child: const Text('取消'),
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
        context.showSnackBar('该设备已在白名单中');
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
      appBar: AppBar(title: const Text('自动接收白名单')),
      body: ResponsiveListView(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 20),
        children: [
          _card(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('启用白名单自动接收'),
                subtitle: const Text(
                  '白名单内的设备发来文件时不再弹窗确认，直接保存到接收目录。请只加入你完全信任的设备。',
                  style: TextStyle(color: Colors.red),
                ),
                value: whitelist.enabled,
                onChanged: (value) async {
                  await ref
                      .redux(receiveWhitelistProvider)
                      .dispatchAsync(SetReceiveWhitelistEnabledAction(value));
                },
              ),
              const Divider(),
              Text(
                whitelist.entries.isEmpty ? '白名单为空：当前没有任何设备会被自动接收' : '白名单共 ${whitelist.entries.length} 条',
                style: const TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 8),
            ],
          ),
          const SizedBox(height: 15),
          _card(
            children: [
              Text('附近设备（一键加入）', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 5),
              if (nearbyDevices.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('暂无发现的设备，请确认双方在同一局域网并且都已打开 LocalSend。', style: TextStyle(color: Colors.grey)),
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
                        if (device.fingerprint.isNotEmpty) '指纹 ${_shortFingerprint(device.fingerprint)}',
                      ].join(' · '),
                      style: const TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                    trailing: IconButton(
                      tooltip: '加入白名单',
                      icon: const Icon(Icons.playlist_add),
                      onPressed: () async => await _addDevice(device),
                    ),
                  ),
            ],
          ),
          const SizedBox(height: 15),
          _card(
            children: [
              Text('手动添加', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 10),
              SegmentedButton<ReceiveWhitelistEntryType>(
                segments: const [
                  ButtonSegment(value: ReceiveWhitelistEntryType.fingerprint, label: Text('指纹'), icon: Icon(Icons.fingerprint)),
                  ButtonSegment(value: ReceiveWhitelistEntryType.ip, label: Text('IP'), icon: Icon(Icons.lan)),
                ],
                selected: {_manualType},
                onSelectionChanged: (value) => setState(() => _manualType = value.first),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _valueController,
                decoration: InputDecoration(
                  labelText: _manualType == ReceiveWhitelistEntryType.fingerprint ? '设备证书指纹' : '设备 IP（如 192.168.1.23）',
                  helperText: _manualType == ReceiveWhitelistEntryType.fingerprint ? '在设备详情页可以复制该设备的指纹' : '只匹配完全相同的 IP',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _aliasController,
                decoration: const InputDecoration(labelText: '备注名称（可选）'),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: _addManual,
                  icon: const Icon(Icons.add),
                  label: const Text('添加'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          _card(
            children: [
              Text('白名单条目', style: Theme.of(context).textTheme.titleMedium),
              if (whitelist.entries.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('还没有条目', style: TextStyle(color: Colors.grey)),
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
                      tooltip: '移除',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async => await _remove(entry),
                    ),
                  ),
            ],
          ),
          const SizedBox(height: 20),
          const Text(
            '匹配规则：指纹或 IP 任意一项命中即自动接收。指纹来自 TLS 证书，无法伪造，且设备换 IP 后依然有效，建议优先使用指纹。',
            style: TextStyle(color: Colors.grey, fontSize: 12),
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
