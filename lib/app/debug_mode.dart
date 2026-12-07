import 'package:flutter/foundation.dart';

/// App-wide debug switch.
///
/// When enabled, the sync dashboard simulates runs so the UI can be reviewed
/// without real snapshots or a reachable peer device.
final ValueNotifier<bool> appDebugMode = ValueNotifier<bool>(false);
