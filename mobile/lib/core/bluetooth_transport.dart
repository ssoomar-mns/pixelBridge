import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:bluetooth_low_energy/bluetooth_low_energy.dart';
import 'secure_channel.dart';

/// Android BLE central used only when the Windows WebSocket cannot be reached.
/// It carries the same JSON sync messages in small, reassembled frames.
class BluetoothFallbackClient {
  static final serviceUuid =
      UUID.fromString('7f9a0001-6f5b-4c8a-9b2a-504958454e54');
  static final writeUuid =
      UUID.fromString('7f9a0002-6f5b-4c8a-9b2a-504958454e54');
  static final notifyUuid =
      UUID.fromString('7f9a0003-6f5b-4c8a-9b2a-504958454e54');
  final CentralManager central = CentralManager();
  final _assembler = _BleAssembler();
  void Function(Map<String, dynamic>)? onMessage;
  String? token;
  Peripheral? _peripheral;
  GATTCharacteristic? _writeCharacteristic;
  GATTCharacteristic? _notifyCharacteristic;
  StreamSubscription? _discoveredSub;
  StreamSubscription? _notifiedSub;

  Future<bool> connect() async {
    try {
      await central.authorize();
    } catch (_) {}
    final done = Completer<bool>();
    _discoveredSub = central.discovered.listen((event) async {
      if (!event.advertisement.serviceUUIDs.contains(serviceUuid) ||
          done.isCompleted) return;
      try {
        await central.stopDiscovery();
        await central.connect(event.peripheral);
        final services = await central.discoverGATT(event.peripheral);
        final service = services.firstWhere((item) => item.uuid == serviceUuid);
        _writeCharacteristic = service.characteristics
            .firstWhere((item) => item.uuid == writeUuid);
        _notifyCharacteristic = service.characteristics
            .firstWhere((item) => item.uuid == notifyUuid);
        _peripheral = event.peripheral;
        await central.setCharacteristicNotifyState(
            event.peripheral, _notifyCharacteristic!,
            state: true);
        _notifiedSub = central.characteristicNotified.listen((notification) {
          if (notification.characteristic.uuid != notifyUuid) return;
          final frame = _assembler.add(notification.value);
          if (frame != null && token != null) {
            SecureChannel.open(frame, token!).then((message) {
              if (message != null) onMessage?.call(message);
            });
          }
        });
        done.complete(true);
      } catch (_) {
        if (!done.isCompleted) done.complete(false);
      }
    });
    try {
      await central.startDiscovery(serviceUUIDs: [serviceUuid]);
      return await done.future
          .timeout(const Duration(seconds: 15), onTimeout: () => false);
    } finally {
      await central.stopDiscovery();
      await _discoveredSub?.cancel();
      _discoveredSub = null;
    }
  }

  Future<void> send(Map<String, dynamic> message) async {
    final peripheral = _peripheral;
    final characteristic = _writeCharacteristic;
    if (peripheral == null || characteristic == null) return;
    try {
      final max = (await central.getMaximumWriteLength(peripheral,
              type: GATTCharacteristicWriteType.withResponse))
          .clamp(80, 180)
          .toInt();
      for (final frame in _BleAssembler.encode(
          await SecureChannel.seal(message, token!), max))
        await central.writeCharacteristic(peripheral, characteristic,
            value: frame, type: GATTCharacteristicWriteType.withResponse);
    } catch (_) {}
  }

  Future<void> dispose() async {
    await _notifiedSub?.cancel();
    if (_peripheral != null) {
      try {
        await central.disconnect(_peripheral!);
      } catch (_) {}
    }
  }
}

class _BleAssembler {
  final _parts = <String, List<String>>{};
  String? add(Uint8List data) {
    final fields = utf8.decode(data, allowMalformed: true).split('|');
    if (fields.length < 5 || fields.first != 'PB1') return null;
    final id = fields[1];
    final index = int.tryParse(fields[2]) ?? 0;
    final total = int.tryParse(fields[3]) ?? 0;
    final list = _parts.putIfAbsent(id, () => List<String>.filled(total, ''));
    if (index < list.length)
      list[index] =
          utf8.decode(base64Url.decode(fields[4]), allowMalformed: true);
    if (list.every((part) => part.isNotEmpty)) {
      _parts.remove(id);
      return list.join();
    }
    return null;
  }

  static List<Uint8List> encode(String text, int max) {
    final id = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final encoded = base64Url.encode(utf8.encode(text));
    final payload = (max - 24).clamp(32, 150);
    final total = (encoded.length / payload).ceil();
    return [
      for (var i = 0; i < total; i++)
        Uint8List.fromList(utf8.encode(
            'PB1|$id|$i|$total|${encoded.substring(i * payload, (i + 1) * payload > encoded.length ? encoded.length : (i + 1) * payload)}'))
    ];
  }
}
