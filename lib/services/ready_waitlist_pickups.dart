import 'dart:async';

/// The staff dashboard lists only queues that can offer a unit right now.
class ReadyWaitlistPickup {
  const ReadyWaitlistPickup({
    required this.equipmentId,
    required this.equipmentName,
    required this.availableUnits,
    required this.waitingStudents,
    this.nextStudentUid,
  });

  final String equipmentId;
  final String equipmentName;
  final int availableUnits;
  final int waitingStudents;
  final String? nextStudentUid;
}

typedef WaitlistStock = ({
  String equipmentId,
  String equipmentName,
  int availableUnits,
});

typedef WaitlistQueue = ({int count, String? nextStudentUid});

/// Combine live stock and queue heads. The stock stream has already
/// excluded checked-out, maintenance, and actively held units.
Stream<List<ReadyWaitlistPickup>> combineReadyWaitlistPickups(
  Stream<List<WaitlistStock>> stock,
  Stream<Map<String, WaitlistQueue>> queues,
) => Stream.multi((events) {
  List<WaitlistStock>? items;
  Map<String, WaitlistQueue>? waiting;
  var finishedSources = 0;

  void emit() {
    final inventory = items;
    final counts = waiting;
    if (inventory == null || counts == null || events.isClosed) return;
    final ready = [
      for (final item in inventory)
        if (counts[item.equipmentId] case final queue?
            when item.availableUnits > 0 && queue.count > 0)
          ReadyWaitlistPickup(
            equipmentId: item.equipmentId,
            equipmentName: item.equipmentName,
            availableUnits: item.availableUnits,
            waitingStudents: queue.count,
            nextStudentUid: queue.nextStudentUid,
          ),
    ]..sort((a, b) => a.equipmentName.compareTo(b.equipmentName));
    events.add(ready);
  }

  void sourceDone() {
    if (++finishedSources == 2) events.close();
  }

  final stockSub = stock.listen(
    (data) {
      items = data;
      emit();
    },
    onError: events.addError,
    onDone: sourceDone,
  );
  final queueSub = queues.listen(
    (data) {
      waiting = data;
      emit();
    },
    onError: events.addError,
    onDone: sourceDone,
  );
  events.onCancel = () async {
    await Future.wait([stockSub.cancel(), queueSub.cancel()]);
  };
});
