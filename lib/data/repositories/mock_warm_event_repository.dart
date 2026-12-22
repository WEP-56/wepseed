import 'dart:async';

import '../mock/mock_data.dart';
import '../models/models.dart';
import 'warm_event_repository.dart';

class MockWarmEventRepository implements WarmEventRepository {
  MockWarmEventRepository() {
    _events = MockData.meEvents(MockData.articles());
  }

  late List<MeEvent> _events;
  final _controller = StreamController<List<MeEvent>>.broadcast();

  @override
  Stream<List<MeEvent>> watch() async* {
    yield List.unmodifiable(_events);
    yield* _controller.stream;
  }

  @override
  Future<void> add(MeEvent event) async {
    if (event.type == MeEventType.specimen) {
      if (event.id.startsWith('capsule:')) {
        _events = [event, ..._events.where((e) => e.id != event.id)];
        if (!_controller.isClosed) {
          _controller.add(List.unmodifiable(_events));
        }
        return;
      }
      if (_events.any((e) => e.id == event.id)) return;
    }
    _events = [event, ..._events];
    if (!_controller.isClosed) {
      _controller.add(List.unmodifiable(_events));
    }
  }

  @override
  Future<void> remove(String id) async {
    _events = _events.where((e) => e.id != id).toList();
    if (!_controller.isClosed) {
      _controller.add(List.unmodifiable(_events));
    }
  }

  @override
  Future<void> removeByTypes(Set<MeEventType> types) async {
    _events = _events.where((e) => !types.contains(e.type)).toList();
    if (!_controller.isClosed) {
      _controller.add(List.unmodifiable(_events));
    }
  }

  @override
  Future<void> recordRead(Article article, DateTime at) async {}

  void dispose() {
    _controller.close();
  }
}
