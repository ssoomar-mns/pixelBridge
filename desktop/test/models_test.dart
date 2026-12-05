import 'package:flutter_test/flutter_test.dart';
import 'package:pixelbridge_desktop/core/models.dart';

void main() {
  test('ticket status names', () {
    final t = TicketDto.fromRow({'id': '1', 'subject': 'Help', 'status': 'pending', 'ticket_messages': []});
    expect(t.statusName, 'Waiting on you');
  });
}
