import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:bluetooth_low_energy/bluetooth_low_energy.dart';
import 'secure_channel.dart';

/// BLE fallback transport. Wi-Fi remains the primary path; this transport is
/// deliberately a small GATT message tunnel so the existing sync protocol can
/// be reused without duplicating every feature.
class BluetoothFallbackHost {
  static final serviceUuid =
      UUID.fromString('7f9a0001-6f5b-4c8a-9b2a-504958454e54');
  static final writeUuid =
      UUID.fromString('7f9a0002-6f5b-4c8a-9b2a-504958454e54');
  static final notifyUuid =
      UUID.fromString('7f9a0003-6f5b-4c8a-9b2a-504958454e54');
  final PeripheralManager peripheral = PeripheralManager();
  final _assembler = _BleAssembler();
  void Function(Map<String, dynamic>)? onMessage;
  String? token;
  Central? _central;
  late final GATTCharacteristic _writeCharacteristic;
  late final GATTCharacteristic _notifyCharacteristic;
  StreamSubscription? _writeSub;
  StreamSubscription? _notifySub;
  bool _started = false;

  Future<void> start() async {
    if (_started) return;
    try {
      _writeCharacteristic =
          GATTCharacteristic.mutable(uuid: writeUuid, properties: [
        GATTCharacteristicProperty.write,
        GATTCharacteristicProperty.writeWithoutResponse
      ], permissions: [
        GATTCharacteristicPermission.write
      ], descriptors: []);
      _notifyCharacteristic = GATTCharacteristic.mutable(
          uuid: notifyUuid,
          properties: [GATTCharacteristicProperty.notify],
          permissions: [],
          descriptors: []);
      await peripheral.addService(GATTService(
          uuid: serviceUuid,
          isPrimary: true,
          includedServices: [],
          characteristics: [_writeCharacteristic, _notifyCharacteristic]));
      _writeSub = peripheral.characteristicWriteRequested.listen((event) async {
        await peripheral.respondWriteRequest(event.request);
        final frame = _assembler.add(event.request.value);
        if (frame != null && token != null) {
          final message = await SecureChannel.open(frame, token!);
          if (message != null) onMessage?.call(message);
        }
      });
      _notifySub = peripheral.characteristicNotifyStateChanged.listen((event) {
        if (event.characteristic.uuid == notifyUuid && event.state)
          _central = event.central;
      });
      await peripheral
          .startAdvertising(Advertisement(serviceUUIDs: [serviceUuid]));
      _started = true;
    } catch (_) {
      // Bluetooth is optional. A missing adapter must never prevent Wi-Fi sync.
    }
  }

  Future<void> send(Map<String, dynamic> message) async {
    final central = _central;
    if (!_started || central == null) return;
    try {
      final max =
          (await peripheral.getMaximumNotifyLength(central)).clamp(80, 180);
      final encoded =
          _BleAssembler.encode(await SecureChannel.seal(message, token!), max);
      for (final frame in encoded) {
        await peripheral.notifyCharacteristic(central, _notifyCharacteristic,
            value: frame);
      }
    } catch (_) {}
  }

  Future<void> stop() async {
    await _writeSub?.cancel();
    await _notifySub?.cancel();
    try {
      await peripheral.stopAdvertising();
      await peripheral.removeAllServices();
    } catch (_) {}
    _started = false;
    _central = null;
  }
}

class _BleAssembler {
  final _parts = <String, List<String>>{};
  String? add(Uint8List data) {
    final raw = utf8.decode(data, allowMalformed: true);
    final fields = raw.split('|');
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
