import 'package:localsend_app/model/persistence/receive_whitelist.dart';
import 'package:test/test.dart';

void main() {
  group('ReceiveWhitelist.matches', () {
    test('Should match by fingerprint, case and whitespace insensitive', () {
      final whitelist = ReceiveWhitelist(
        enabled: true,
        entries: [
          ReceiveWhitelistEntry.fingerprint(fingerprint: ' AB:CD:EF01 ', alias: 'Phone'),
        ],
      );
      expect(whitelist.matches(fingerprint: 'ab:cd:ef01'), isTrue);
      expect(whitelist.matches(fingerprint: 'AB:CD:EF01'), isTrue);
    });

    test('Should not match legacy IP entries (fingerprint-only rule)', () {
      final whitelist = ReceiveWhitelist(
        enabled: true,
        entries: [
          ReceiveWhitelistEntry(value: '192.168.1.23', type: ReceiveWhitelistEntryType.ip, alias: 'PC'),
        ],
      );
      expect(whitelist.matches(fingerprint: null), isFalse);
      expect(whitelist.matches(fingerprint: '192.168.1.23'), isFalse);
      expect(whitelist.matches(fingerprint: 'bbbb'), isFalse);
    });

    test('Should not match an unknown fingerprint (manual confirmation)', () {
      final whitelist = ReceiveWhitelist(
        enabled: true,
        entries: [
          ReceiveWhitelistEntry.fingerprint(fingerprint: 'aaaa', alias: 'Phone'),
        ],
      );
      expect(whitelist.matches(fingerprint: 'bbbb'), isFalse);
      expect(whitelist.matches(), isFalse);
    });

    test('Should not match when disabled, even if an entry hits', () {
      final whitelist = ReceiveWhitelist(
        enabled: false,
        entries: [
          ReceiveWhitelistEntry.fingerprint(fingerprint: 'aaaa', alias: 'Phone'),
        ],
      );
      expect(whitelist.matches(fingerprint: 'aaaa'), isFalse);
    });

    test('Should not match when empty', () {
      const whitelist = ReceiveWhitelist.empty;
      expect(whitelist.matches(fingerprint: 'aaaa'), isFalse);
    });

    test('contains() should ignore the enabled flag', () {
      final whitelist = ReceiveWhitelist(
        enabled: false,
        entries: [
          ReceiveWhitelistEntry.fingerprint(fingerprint: 'aaaa', alias: 'Phone'),
        ],
      );
      expect(whitelist.contains(fingerprint: 'aaaa'), isTrue);
    });
  });

  group('ReceiveWhitelist JSON round-trip', () {
    test('Should serialize and deserialize without loss', () {
      // ReceiveWhitelistEntry.fingerprint/ip are factory constructors, which
      // cannot be const, so the list literal is not a constant expression.
      final whitelist = ReceiveWhitelist(
        enabled: true,
        entries: [
          ReceiveWhitelistEntry.fingerprint(fingerprint: 'AB:CD', alias: 'Phone'),
          ReceiveWhitelistEntry(value: '192.168.1.23', type: ReceiveWhitelistEntryType.ip, alias: 'PC'),
        ],
      );
      final restored = ReceiveWhitelist.fromJsonString(whitelist.toJsonString());
      expect(restored.enabled, isTrue);
      expect(restored.entries.length, 2);
      expect(restored.entries[0].type, ReceiveWhitelistEntryType.fingerprint);
      expect(restored.entries[0].value, 'AB:CD');
      expect(restored.entries[1].type, ReceiveWhitelistEntryType.ip);
      expect(restored.entries[1].value, '192.168.1.23');
    });

    test('Should return empty on broken input', () {
      final broken1 = ReceiveWhitelist.fromJsonString('not json');
      expect(broken1.enabled, isFalse);
      expect(broken1.entries, isEmpty);
      final broken2 = ReceiveWhitelist.fromJsonString('{"entries": "oops"}');
      expect(broken2.enabled, isFalse);
      expect(broken2.entries, isEmpty);
    });
  });
}
