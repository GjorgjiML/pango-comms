// Icarus Pango addition — Apache-2.0

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pango/pango/assets/pango_settings.dart';
import 'package:pango/pango/sidecar/sidecar_client.dart';
import 'package:path/path.dart' as p;

/// The one sidecar process the app talks to. It starts on the first request
/// and is killed with the provider container.
final sidecarClientProvider = Provider<SidecarClient>((ref) {
  final storage = PangoSettings.load().storageRoot();
  final client = SidecarClient(SidecarCommand.resolve(
      managedUv: p.join(storage, 'tools', 'uv', 'uv.exe')));
  ref.onDispose(client.dispose);
  return client;
});
