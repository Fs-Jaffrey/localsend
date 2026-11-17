import 'dart:convert';

/// How a whitelist entry identifies a sender.
enum ReceiveWhitelistEntryType {
  /// The TLS certificate fingerprint of the sender (unspoofable, survives IP changes).
  fingerprint,

  /// The IPv4/IPv6 address of the sender (survives app reinstalls / cert resets).
  ip,
}

/// One entry of the auto-accept whitelist.
///
/// Unlike [FavoriteDevice] this class is intentionally plain: it is only
/// serialized as JSON into a `SharedPreferences` string list, so no code
/// generation (`dart_mappable`) is required.
class ReceiveWhitelistEntry {
  /// The fingerprint or IP, depending on [type].
  final String value;

  final ReceiveWhitelistEntryType type;

  /// Human readable name (device alias at the time it was added).
  final String alias;

  /// When the entry was added (milliseconds since epoch).
  final int? addedAt;

  const ReceiveWhitelistEntry({
    required this.value,
    required this.type,
    required this.alias,
    this.addedAt,
  });

  factory ReceiveWhitelistEntry.fingerprint({
    required String fingerprint,
    required String alias,
  }) {
    return ReceiveWhitelistEntry(
      value: fingerprint.trim(),
      type: ReceiveWhitelistEntryType.fingerprint,
      alias: alias,
      addedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  factory ReceiveWhitelistEntry.ip({
    required String ip,
    required String alias,
  }) {
    return ReceiveWhitelistEntry(
      value: ip.trim(),
      type: ReceiveWhitelistEntryType.ip,
      alias: alias,
      addedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  String get displayName => alias.isEmpty ? value : alias;

  String get typeLabel => switch (type) {
    ReceiveWhitelistEntryType.fingerprint => 'Fingerprint',
    ReceiveWhitelistEntryType.ip => 'IP',
  };

  ReceiveWhitelistEntry copyWith({String? alias}) {
    return ReceiveWhitelistEntry(
      value: value,
      type: type,
      alias: alias ?? this.alias,
      addedAt: addedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'value': value,
    'type': type.name,
    'alias': alias,
    if (addedAt != null) 'addedAt': addedAt,
  };

  static ReceiveWhitelistEntry fromJson(Map<String, dynamic> json) {
    return ReceiveWhitelistEntry(
      value: json['value'] as String,
      type: ReceiveWhitelistEntryType.values.firstWhere(
        (e) => e.name == json['type'],
        orElse: () => ReceiveWhitelistEntryType.fingerprint,
      ),
      alias: (json['alias'] as String?) ?? '',
      addedAt: json['addedAt'] as int?,
    );
  }
}

/// Complete auto-accept whitelist configuration.
class ReceiveWhitelist {
  /// When false, the list is kept but nothing is auto accepted.
  final bool enabled;

  final List<ReceiveWhitelistEntry> entries;

  const ReceiveWhitelist({
    this.enabled = false,
    this.entries = const [],
  });

  static const empty = ReceiveWhitelist();

  bool get isNotEmpty => entries.isNotEmpty;

  ReceiveWhitelist copyWith({
    bool? enabled,
    List<ReceiveWhitelistEntry>? entries,
  }) {
    return ReceiveWhitelist(
      enabled: enabled ?? this.enabled,
      entries: entries ?? this.entries,
    );
  }

  /// Whether this sender is allowed to skip the confirmation dialog.
  ///
  /// Only the device ID (certificate fingerprint) is matched.
  bool matches({String? fingerprint}) {
    if (!enabled || entries.isEmpty) {
      return false;
    }

    if (fingerprint != null && fingerprint.trim().isNotEmpty) {
      final normalized = _normalize(fingerprint);
      if (entries.any((e) => e.type == ReceiveWhitelistEntryType.fingerprint && _normalize(e.value) == normalized)) {
        return true;
      }
    }

    return false;
  }

  /// Whether [fingerprint] is already part of the list.
  bool contains({String? fingerprint}) {
    if (fingerprint != null && fingerprint.trim().isNotEmpty) {
      final normalized = _normalize(fingerprint);
      if (entries.any((e) => e.type == ReceiveWhitelistEntryType.fingerprint && _normalize(e.value) == normalized)) {
        return true;
      }
    }
    return false;
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'entries': entries.map((e) => e.toJson()).toList(),
  };

  String toJsonString() => jsonEncode(toJson());

  static ReceiveWhitelist fromJson(Map<String, dynamic> json) {
    return ReceiveWhitelist(
      enabled: (json['enabled'] as bool?) ?? false,
      entries: (json['entries'] as List?)?.map((e) => ReceiveWhitelistEntry.fromJson(Map<String, dynamic>.from(e as Map))).toList() ?? const [],
    );
  }

  static ReceiveWhitelist fromJsonString(String raw) {
    if (raw.trim().isEmpty) {
      return ReceiveWhitelist.empty;
    }
    try {
      return fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return ReceiveWhitelist.empty;
    }
  }
}

String _normalize(String value) => value.trim().toLowerCase();
