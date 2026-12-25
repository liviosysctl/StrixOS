// Feeds the server list of StrixLAB (termphin-servers.json, path in the define SERVERS) to the
// import of the app itself and checks what comes out. Run by passthru.serversImportCheck.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:termphin/services/backup/export_service.dart';
import 'package:termphin/services/storage/profile_storage.dart';

import '../../support/secure_storage_channel.dart';

void main() {
  test('the import takes every server of the list as it is', () async {
    SharedPreferences.setMockInitialValues({});
    mockSecureStorage();
    final raw = File(const String.fromEnvironment('SERVERS')).readAsStringSync();

    final service = ExportService();
    final result = await service.importFromJson(raw, const ImportOptions());
    expect(result.profiles.added, 17);
    expect(result.skippedRecords, 0);

    final profiles = await ProfileStorage().loadProfiles();
    expect(profiles, hasLength(17));
    for (final p in profiles) {
      expect(p.name, startsWith('DEG-'));
      expect(p.host, matches(RegExp(r'^172\.16\.\d+\.\d+$')));
      expect(p.username, 'livio');
      expect(p.port, 22);
      expect(p.useAgent, isFalse);
      expect(p.password, isNull);
      expect(p.privateKey, isNull);
      final hypervisor = p.name.startsWith('DEG-HV-');
      expect(p.jumpHostProfileId, hypervisor ? isNull : 'strixlab-deg-hv-01');
    }
    final ids = profiles.map((p) => p.id).toSet();
    expect(ids.contains('strixlab-deg-hv-01'), isTrue);
    expect(
      profiles.every((p) => p.jumpHostProfileId == null || ids.contains(p.jumpHostProfileId)),
      isTrue,
    );
    // ignore: avoid_print
    print('IMPORTED ${profiles.length} added=${result.profiles.added} skipped=${result.skippedRecords}');
  });
}
