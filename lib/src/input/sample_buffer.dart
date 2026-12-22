import 'dart:typed_data';

enum SampleKind { motion, down, up, cancel }

/// Keeps pointer samples from their arrival until the engine reads them.
///
/// It has a fixed size. When it is full, it joins the two oldest neighbouring
/// motion samples. The path gets coarser, but a button event is never lost.
class SampleBuffer {
  SampleBuffer({int capacity = 512})
    : assert(capacity >= 8 && (capacity & (capacity - 1)) == 0),
      _time = Float64List(capacity),
      _x = Float64List(capacity),
      _y = Float64List(capacity),
      _kind = Uint8List(capacity),
      _buttons = List<int>.filled(capacity, 0),
      _next = Uint32List(capacity),
      _previous = Uint32List(capacity) {
    for (var i = 0; i < capacity - 1; i++) {
      _next[i] = i + 1;
    }
  }

  final Float64List _time, _x, _y;
  final Uint8List _kind;
  final List<int> _buttons;
  final Uint32List _next, _previous;
  int _head = -1, _tail = -1, _free = 0, _scan = -1, _count = 0;
  int _joined = 0;
  bool _taking = false, _hasTime = false;
  double _lastTime = 0;

  int get pending => _count;
  int get joined => _joined;

  bool add({
    required double time,
    required double x,
    required double y,
    required SampleKind kind,
    int buttons = 0,
  }) {
    if (_count == _time.length) {
      // Samples before the cursor have no neighbour to join with, and new samples
      // go to the end. So the search never starts from the beginning again.
      while (_scan != _tail &&
          !(_kind[_scan] == 0 &&
              _kind[_next[_scan]] == 0 &&
              _buttons[_scan] == _buttons[_next[_scan]])) {
        _scan = _next[_scan];
      }
      if (_scan == _tail) return false;
      final newer = _next[_scan];
      _remove(_scan);
      _scan = newer;
      _joined++;
    }

    if (_hasTime && time < _lastTime) time = _lastTime;
    _lastTime = time;
    _hasTime = true;
    final slot = _free;
    _free = _next[slot];
    _time[slot] = time;
    _x[slot] = x;
    _y[slot] = y;
    _kind[slot] = kind.index;
    _buttons[slot] = buttons;
    if (_count == 0) {
      _head = slot;
      _scan = slot;
      _next[slot] = slot;
      _previous[slot] = slot;
    } else {
      _next[_tail] = slot;
      _previous[slot] = _tail;
      _next[slot] = _head;
      _previous[_head] = slot;
    }
    _tail = slot;
    _count++;
    return true;
  }

  void _remove(int slot) {
    if (_count == 1) {
      _head = _tail = _scan = -1;
    } else {
      final before = _previous[slot];
      final after = _next[slot];
      _next[before] = after;
      _previous[after] = before;
      if (_head == slot) _head = after;
      if (_tail == slot) _tail = before;
      if (_scan == slot) _scan = after;
    }
    _count--;
    _next[slot] = _free;
    _free = slot;
  }

  void take(
    void Function(double time, double x, double y, SampleKind kind, int buttons)
    visit,
  ) {
    if (_taking) throw StateError('Already taking samples');
    _taking = true;
    try {
      while (_count != 0) {
        final slot = _head;
        final time = _time[slot];
        final x = _x[slot];
        final y = _y[slot];
        final kind = SampleKind.values[_kind[slot]];
        final buttons = _buttons[slot];
        _remove(slot);
        visit(time, x, y, kind, buttons);
      }
    } finally {
      _taking = false;
    }
  }

  void clear() {
    while (_count != 0) {
      _remove(_head);
    }
    _joined = 0;
    _hasTime = false;
  }
}
