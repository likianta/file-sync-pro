import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:marionette_flutter/marionette_flutter.dart';
import 'package:path/path.dart' as p;

import 'app/android_app.dart';
import 'app/app.dart';
import 'app/gui_config.dart';
import 'features/sync/application/sync_pair_config.dart';

Future<void> main() async {
  if (kDebugMode && !kIsWeb) {
    MarionetteBinding.ensureInitialized();
  } else {
    WidgetsFlutterBinding.ensureInitialized();
  }

  if (!kIsWeb && Platform.isAndroid) {
    runApp(const AndroidFileServerApp());
    return;
  }

  final projectRoot =
      SyncPairConfig.findProjectRoot(
        executablePath: Platform.resolvedExecutable,
      ) ??
      Directory.current.path;

  final guiConfig = await GuiConfig.load(
    p.join(projectRoot, 'tool', 'gui.config.json'),
  );
  AppFonts.configure(guiConfig);

  runApp(
    FileSyncProApp(
      projectRoot: projectRoot,
      clientConfigPath: p.join(projectRoot, 'tool', 'sync.config.json'),
      serverConfigPath: p.join(projectRoot, 'tool', 'file_server.config.json'),
    ),
  );
}
