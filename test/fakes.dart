// SPDX-License-Identifier: GPL-3.0-only
/// Invented network, airplane mode and power profile, so that a test never
/// reaches this computer's radios, settings or screen. Each one writes its calls down.
library;

import 'dart:async';
import 'dart:io';

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/system_services.dart';
import 'package:licorice_nook_bar/capture_notice.dart';
import 'package:licorice_nook_bar/capture_tools.dart';
import 'package:licorice_nook_bar/folder_portal.dart';
import 'package:licorice_nook_bar/recorder.dart';
import 'package:licorice_nook_bar/state.dart';

WifiNetwork wifi(
  String ssid, {
  bool connected = false,
  bool saved = false,
  WifiSecurity security = WifiSecurity.wpaPersonal,
  int strength = 70,
}) => WifiNetwork(
  ssid: ssid,
  ssidBytes: ssid.codeUnits,
  security: security,
  strength: strength,
  frequency: 5200,
  devicePath: '/synthetic/wifi',
  networkPath: '/synthetic/$ssid',
  savedNetworkPath: saved ? '/synthetic/saved/$ssid' : null,
  connected: connected,
  available: true,
  supported: true,
);

NetworkSnapshot network({
  bool enabled = true,
  List<WifiNetwork> networks = const [],
}) => NetworkSnapshot(
  serviceAvailable: true,
  wifiDeviceAvailable: true,
  wirelessHardwareEnabled: true,
  wirelessEnabled: enabled,
  status: networks.any((n) => n.connected)
      ? NetworkConnectivityStatus.online
      : NetworkConnectivityStatus.disconnected,
  networks: networks,
  activeNetworkPath:
      networks.where((n) => n.connected).firstOrNull?.networkPath ?? '',
  devicePath: '/synthetic/wifi',
  lastScan: 0,
  radioPermission: NetworkPermission.allowed,
  controlPermission: NetworkPermission.allowed,
  modifyPermission: NetworkPermission.allowed,
);

class FakeNetwork extends NetworkConnectivityController {
  FakeNetwork([this.first]);
  final NetworkSnapshot? first;
  final calls = <String>[];
  @override
  NetworkConnectivityState build() => NetworkConnectivityState(
    snapshot: first ?? NetworkSnapshot.unavailable(),
    initializing: false,
    scanning: false,
    radioChanging: false,
    busyNetworks: const {},
  );
  void show(NetworkConnectivityState value) => state = value;
  @override
  Future<void> setWirelessEnabled(bool enabled) async =>
      calls.add('radio $enabled');
  @override
  Future<void> scan() async => calls.add('scan');
  @override
  Future<void> refresh() async => calls.add('refresh');
  @override
  Future<void> connect(WifiNetwork network, {String? password}) async =>
      calls.add('connect ${network.ssid} ${password ?? '-'}');
  @override
  Future<void> disconnect(WifiNetwork network) async =>
      calls.add('disconnect ${network.ssid}');
  @override
  Future<void> forget(WifiNetwork network) async =>
      calls.add('forget ${network.ssid}');
  @override
  void clearError() => state = state.copyWith(clearError: true);
}

class FakeAirplane extends AirplaneModeController {
  final calls = <bool>[];
  @override
  AirplaneModeState build() => const AirplaneModeState(enabled: false);
  @override
  Future<void> setEnabled(bool enabled) async {
    calls.add(enabled);
    state = state.copyWith(enabled: enabled);
  }
}

class FakePower extends DesktopPowerModesController {
  final calls = <String>[];
  @override
  DesktopPowerModesState build() =>
      DesktopPowerModesState.initial().copyWith(systemAvailable: true);
  @override
  Future<void> refresh() async {}
  @override
  Future<void> selectSystemProfile(String profile) async {
    calls.add(profile);
    state = state.copyWith(systemProfile: profile);
  }
}

class FakeProfiles implements PowerProfileService {
  const FakeProfiles();
  @override
  Future<String?> read() async => PowerProfile.balanced;
  @override
  Future<PowerProfiles?> readProfiles() async => const (
    active: PowerProfile.balanced,
    available: [
      PowerProfile.powerSave,
      PowerProfile.balanced,
      PowerProfile.performance,
    ],
  );
  @override
  Future<bool> write(String profile) =>
      throw StateError('A test changed the power profile');
}

DesktopNotification message(
  int id, {
  String app = 'Test files',
  String title = '',
  String body = 'An invented message.',
  bool clearable = true,
  String group = '',
  List<DesktopNotificationAction> actions = const [],
  DateTime? at,
}) => DesktopNotification(
  id: id,
  sender: 'synthetic.sender',
  appName: app,
  appIcon: '',
  summary: title.isEmpty ? 'Message $id' : title,
  body: body,
  actions: actions,
  urgency: DesktopNotificationUrgency.normal,
  category: '',
  desktopEntry: app.toLowerCase().replaceAll(' ', '.'),
  imagePath: '',
  imageData: null,
  resident: false,
  transient: false,
  suppressSound: true,
  actionIcons: false,
  soundName: '',
  soundFile: '',
  x: 0,
  y: 0,
  hasPosition: false,
  progress: 0,
  hasProgress: false,
  expireTimeoutMs: 0,
  clearable: clearable,
  groupKey: group,
  timeMs: (at ?? DateTime(2030)).millisecondsSinceEpoch,
);

/// Takes messages away the way Denial does, without a notification service.
class FakeNotifications extends DesktopNotificationsController {
  FakeNotifications(this.first);
  final List<DesktopNotification> first;
  final calls = <String>[];

  /// Whether the service does what it is asked.
  bool works = true;

  @override
  DesktopNotificationsState build() => _of(first);
  DesktopNotificationsState _of(List<DesktopNotification> all) =>
      DesktopNotificationsState(
        history: [
          for (final one in all)
            DesktopNotificationRecord(
              notification: one,
              sequence: one.id,
              unread: true,
            ),
        ],
        active: {for (final one in all) one.id: one},
      );
  void show(List<DesktopNotification> all) => state = _of(all);
  void _keep(bool Function(DesktopNotification) test) => state = state.copyWith(
    history: [
      for (final record in state.history)
        if (test(record.notification)) record,
    ],
  );
  @override
  bool dismissFromHistory(int id) {
    calls.add('dismiss $id');
    if (works) _keep((n) => n.id != id);
    return works;
  }

  @override
  void clearAll() {
    calls.add('clear all');
    _keep((n) => !n.clearable);
  }

  @override
  bool invokeAction(int id, String action) {
    calls.add('action $id $action');
    return works;
  }

  @override
  void setDoNotDisturb(bool enabled) {
    calls.add('silent $enabled');
    state = state.copyWith(doNotDisturb: enabled);
  }
}

BluetoothDeviceInfo device(
  String name, {
  bool connected = false,
  bool paired = true,
  String icon = 'audio-headset',
}) => BluetoothDeviceInfo(
  objectPath: '/synthetic/$name',
  adapterPath: '/synthetic',
  address: '00:00:00:00:00:01',
  name: name,
  icon: icon,
  connected: connected,
  paired: paired,
  trusted: paired,
  blocked: false,
  servicesResolved: connected,
  signalStrength: null,
);

BluetoothState bluetooth({
  bool powered = true,
  List<BluetoothDeviceInfo> devices = const [],
  BluetoothPairingRequest? pairing,
}) => BluetoothState(
  serviceAvailable: true,
  available: true,
  adapterName: 'Test adapter',
  powered: powered,
  discovering: false,
  pairable: true,
  devices: devices,
  initializing: false,
  refreshing: false,
  scanning: false,
  powerChanging: false,
  busyDevices: const {},
  pairingRequest: pairing,
);

class FakeBluetooth extends BluetoothController {
  FakeBluetooth(this.first);
  final BluetoothState first;
  final calls = <String>[];
  @override
  BluetoothState build() => first;
  void show(BluetoothState value) => state = value;
  @override
  Future<void> setPowered(bool powered) async => calls.add('power $powered');
  @override
  Future<void> scan() async => calls.add('scan');
  @override
  Future<void> pair(BluetoothDeviceInfo device) async =>
      calls.add('pair ${device.name}');
  @override
  Future<void> toggleConnection(BluetoothDeviceInfo device) async =>
      calls.add('toggle ${device.name}');
  @override
  Future<void> remove(BluetoothDeviceInfo device) async =>
      calls.add('remove ${device.name}');
  @override
  void respondToPairing({required bool accepted, String? response}) =>
      calls.add('answer $accepted ${response ?? '-'}');
}

/// Someone's afternoon: a network, two devices and four notifications.
final everyday = (
  network: network(
    networks: [
      wifi('Test network', connected: true, saved: true),
      wifi('Neighbour', strength: 40),
      wifi('Cafe', security: WifiSecurity.open, strength: 25),
    ],
  ),
  bluetooth: bluetooth(
    devices: [
      device('Test headphones', connected: true),
      device('Test keyboard', icon: 'input-keyboard'),
      device('Unknown speaker', paired: false, icon: ''),
    ],
  ),
  messages: [
    message(
      4,
      app: 'Test chat',
      group: 'chat',
      title: 'Invented friend',
      body: 'Are we still meeting at six?',
      at: DateTime(2030, 1, 1, 11, 58),
      actions: const [DesktopNotificationAction(key: 'reply', label: 'Reply')],
    ),
    message(
      3,
      app: 'Test chat',
      group: 'chat',
      title: 'Another friend',
      body: 'The invented photos are ready.',
      at: DateTime(2030, 1, 1, 11, 40),
    ),
    message(
      2,
      title: 'Download finished',
      body: 'invented-archive.zip',
      at: DateTime(2030, 1, 1, 9),
    ),
    message(
      1,
      app: 'Test updates',
      title: 'Updates are being installed',
      body: 'Keep the computer on.',
      clearable: false,
      at: DateTime(2029, 12, 30),
    ),
  ],
);

/// The end of a picture that is whole, after its start.
const pngBytes = [
  ...[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a],
  ...[0, 0, 0, 0, 0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82],
];

typedef FakeNotice = ({
  String title,
  String detail,
  Duration length,
  bool failed,
  String? action,
  void Function()? onAction,
});

/// Everything a capture asks of the system. Nothing real is ever captured,
/// opened or shown.
class CaptureWorld
    implements CaptureTools, FolderPicker, CaptureNotices, Recorder {
  final calls = <String>[];
  final notices = <FakeNotice>[];
  bool grim = true, slurp = true, recorder = true;
  RegionColors? colors;
  Completer<String?>? selection;
  String? area = '10,20 300x200';
  Future<void> Function(File file)? write;
  Future<bool> Function()? leaves;

  Future<bool> hide() async {
    calls.add('hide');
    if (leaves case final leaves?) return leaves();
    sidebar.close(forCapture: true);
    return true;
  }

  @override
  Future<String?> selectRegion(RegionColors colors) {
    calls.add('select');
    this.colors = colors;
    return selection?.future ?? Future.value(area);
  }

  @override
  void cancelSelection() {
    calls.add('cancel selection');
    if (selection?.isCompleted == false) selection!.complete(null);
  }

  @override
  Future<void> shoot(ScreenPart part, File file) async {
    calls.add('shoot ${part.monitor ?? part.area}');
    await (write ?? (file) => file.writeAsBytes(pngBytes))(file);
  }

  @override
  void dispose() {}

  /// What the folder dialog answers.
  Completer<String?>? dialog;
  String? asked;

  @override
  Future<String?> pick({
    required String current,
    required void Function() onAsked,
  }) async {
    calls.add('pick');
    asked = current;
    if (dialog case final dialog?) {
      onAsked();
      return dialog.future;
    }
    throw const PortalException();
  }

  @override
  void cancel() {
    calls.add('cancel dialog');
    if (dialog?.isCompleted == false) dialog!.complete(null);
  }

  @override
  Future<bool> show({
    required String title,
    required String detail,
    required Duration length,
    bool failed = false,
    String? action,
    void Function()? onAction,
  }) async {
    notices.add((
      title: title,
      detail: detail,
      length: length,
      failed: failed,
      action: action,
      onAction: onAction,
    ));
    return true;
  }

  @override
  Future<void> clear() async => calls.add('clear');

  Future<bool> openFolder(String folder) async {
    calls.add('open $folder');
    return true;
  }

  /// What the recorder lists, or null when it does not answer.
  List<AudioSource>? audio = const [
    AudioSource('test.speakers.monitor', 'Test speakers'),
    AudioSource('test.screen.monitor', 'Test screen'),
    AudioSource('test.microphone', 'Test microphone'),
    AudioSource('test.headset', 'Test headset'),
  ];
  final plans = <RecordingPlan>[];
  final runs = <FakeRun>[];

  /// What a recording does as soon as it starts, instead of recording.
  void Function(FakeRun run)? begin;

  @override
  Future<List<AudioSource>?> sources() async => audio;

  @override
  Future<RecorderRun> start(RecordingPlan plan) async {
    calls.add('record ${plan.monitor ?? plan.region}');
    plans.add(plan);
    final run = FakeRun(File(plan.file));
    runs.add(run);
    (begin ?? (run) => run.file.writeAsBytesSync(mp4Start))(run);
    return run;
  }
}

/// One part of an MP4: its length, its name and what is in it.
List<int> mp4Part(String name, [List<int> content = const []]) => [
  ...[0, 0, 0, 8 + content.length],
  ...name.codeUnits,
  ...content,
];
final mp4Start = [
  ...mp4Part('ftyp', [1, 2, 3, 4]),
  ...mp4Part('mdat', [5, 6]).take(9),
];
final mp4Whole = [
  ...mp4Part('ftyp', [1, 2, 3, 4]),
  ...mp4Part('mdat', [5, 6]),
  ...mp4Part('moov', [7]),
];

/// A recorder that is told by the test what to do. By itself it finishes its
/// file when it is stopped.
class FakeRun implements RecorderRun {
  FakeRun(this.file);
  final File file;
  final _done = Completer<RecorderEnd>();
  final _full = Completer<void>();
  int stops = 0, forces = 0;

  /// Instead of finishing at once.
  void Function()? onStop;
  void Function()? onForce;

  void end({int code = 0, String error = '', List<int>? bytes}) {
    if (_done.isCompleted) return;
    if (bytes != null) file.writeAsBytesSync(bytes);
    _done.complete((code: code, error: error));
  }

  void fill() => _full.complete();

  @override
  Future<RecorderEnd> get done => _done.future;
  @override
  Future<void> get full => _full.future;
  @override
  void stop() {
    stops++;
    (onStop ?? () => end(bytes: mp4Whole))();
  }

  @override
  void force() {
    forces++;
    (onForce ?? () => end(code: -9))();
  }
}
