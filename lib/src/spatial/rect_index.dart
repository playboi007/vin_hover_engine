import 'dart:math' as math;
import 'dart:typed_data';

/// Finds boxes at a point without scanning every box in large scenes.
class RectIndex {
  int _length = 0;
  int get length => _length;
  Float64List _left = Float64List(0), _top = Float64List(0);
  Float64List _right = Float64List(0), _bottom = Float64List(0);
  Float64List _nl = Float64List(0), _nt = Float64List(0);
  Float64List _nr = Float64List(0), _nb = Float64List(0);
  Int32List _ids = Int32List(0), _first = Int32List(0);
  Int32List _counts = Int32List(0), _stack = Int32List(0);
  int _leaves = 0, _nodes = 0;
  bool _tree = false, _lengthDirty = false, _dirty = false;
  bool _rebuild = false, _canRebuild = false, _visiting = false;

  int debugBuilds = 0, debugRefits = 0, debugRead = 0;

  void setLength(int length) {
    assert(!_visiting);
    if (length < 0) throw RangeError.value(length, 'length');
    if (length == _length) return;
    if (length > _left.length) {
      var capacity = math.max(16, _left.length);
      while (capacity < length) {
        capacity *= 2;
      }
      Float64List grow(Float64List old) =>
          Float64List(capacity)..setAll(0, old);
      _left = grow(_left);
      _top = grow(_top);
      _right = grow(_right);
      _bottom = grow(_bottom);
    }
    if (length > _length) {
      for (var i = _length; i < length; i++) {
        _left[i] = _top[i] = _right[i] = _bottom[i] = 0;
      }
    }
    _length = length;
    _lengthDirty = true;
  }

  void setRect(int id, double left, double top, double right, double bottom) {
    assert(!_visiting);
    RangeError.checkValidIndex(id, _left, 'id', _length);
    bool same(double a, double b) => a == b || (a.isNaN && b.isNaN);
    if (same(_left[id], left) &&
        same(_top[id], top) &&
        same(_right[id], right) &&
        same(_bottom[id], bottom)) {
      return;
    }
    _left[id] = left;
    _top[id] = top;
    _right[id] = right;
    _bottom[id] = bottom;
    _dirty = true;
  }

  void clearRect(int id) => setRect(id, 0, 0, 0, 0);

  void _update() {
    if (_lengthDirty) {
      _tree = _tree ? _length >= 192 : _length > 256;
      if (_tree) _build();
      _lengthDirty = _dirty = _rebuild = false;
      _canRebuild = false;
    } else if (_tree && _rebuild) {
      _build();
      _dirty = _rebuild = false;
      _canRebuild = false;
    } else if (_tree && _dirty) {
      _refit();
      debugRefits++;
      _dirty = false;
      _canRebuild = true;
    } else {
      _dirty = false;
    }
  }

  double _center(double a, double b) {
    final c = a / 2 + b / 2;
    return c.isNaN ? 0 : c;
  }

  void _build() {
    debugBuilds++;
    if (_ids.length < _length) {
      var size = math.max(16, _ids.length);
      while (size < _length) {
        size *= 2;
      }
      _ids = Int32List(size);
    }
    for (var i = 0; i < _length; i++) {
      _ids[i] = i;
    }
    Int32List.view(_ids.buffer, 0, _length).sort(
      (a, b) =>
          _center(_left[a], _right[a]).compareTo(_center(_left[b], _right[b])),
    );
    _leaves = (_length + 15) ~/ 16;
    final slices = math.sqrt(_leaves).ceil();
    final sliceSize = ((_leaves + slices - 1) ~/ slices) * 16;
    for (var start = 0; start < _length; start += sliceSize) {
      final count = math.min(sliceSize, _length - start);
      Int32List.view(_ids.buffer, start * 4, count).sort(
        (a, b) => _center(
          _top[a],
          _bottom[a],
        ).compareTo(_center(_top[b], _bottom[b])),
      );
    }
    _nodes = _leaves;
    var level = _leaves;
    while (level > 1) {
      level = (level + 15) ~/ 16;
      _nodes += level;
    }
    if (_first.length < _nodes) {
      var size = math.max(16, _first.length);
      while (size < _nodes) {
        size *= 2;
      }
      _first = Int32List(size);
      _counts = Int32List(size);
      _stack = Int32List(size);
      _nl = Float64List(size);
      _nt = Float64List(size);
      _nr = Float64List(size);
      _nb = Float64List(size);
    }
    for (var i = 0; i < _leaves; i++) {
      _first[i] = i * 16;
      _counts[i] = math.min(16, _length - i * 16);
    }
    var base = 0, next = _leaves;
    level = _leaves;
    while (level > 1) {
      final parents = (level + 15) ~/ 16;
      for (var i = 0; i < parents; i++) {
        _first[next + i] = base + i * 16;
        _counts[next + i] = math.min(16, level - i * 16);
      }
      base = next;
      next += parents;
      level = parents;
    }
    _refit();
  }

  void _refit() {
    for (var i = 0; i < _nodes; i++) {
      var l = double.infinity, t = double.infinity;
      var r = double.negativeInfinity, b = double.negativeInfinity;
      for (var j = _first[i]; j < _first[i] + _counts[i]; j++) {
        final id = i < _leaves ? _ids[j] : j;
        final x0 = i < _leaves ? _left[id] : _nl[id];
        final y0 = i < _leaves ? _top[id] : _nt[id];
        final x1 = i < _leaves ? _right[id] : _nr[id];
        final y1 = i < _leaves ? _bottom[id] : _nb[id];
        if (!(x0 < x1 && y0 < y1)) continue;
        l = math.min(l, x0);
        t = math.min(t, y0);
        r = math.max(r, x1);
        b = math.max(b, y1);
      }
      _nl[i] = l;
      _nt[i] = t;
      _nr[i] = r;
      _nb[i] = b;
    }
  }

  void query(double x, double y, void Function(int id) visit) {
    if (_visiting) throw StateError('Nested query');
    _visiting = true;
    try {
      _update();
      debugRead = 0;
      var found = 0;
      void check(int id) {
        debugRead++;
        if (_left[id] <= x &&
            x < _right[id] &&
            _top[id] <= y &&
            y < _bottom[id]) {
          found++;
          visit(id);
        }
      }

      if (!_tree) {
        for (var i = 0; i < _length; i++) {
          check(i);
        }
      } else {
        var sp = 0;
        _stack[sp++] = _nodes - 1;
        while (sp > 0) {
          final node = _stack[--sp];
          if (!(_nl[node] <= x &&
              x < _nr[node] &&
              _nt[node] <= y &&
              y < _nb[node])) {
            continue;
          }
          final end = _first[node] + _counts[node];
          for (var j = _first[node]; j < end; j++) {
            if (node < _leaves) {
              check(_ids[j]);
            } else {
              _stack[sp++] = j;
            }
          }
        }
        // Rebuild once after changes when most entries were read but few hit.
        // Many real overlaps have many hits, so they do not trigger a rebuild.
        if (_canRebuild && debugRead > _length ~/ 2 && debugRead > found * 8) {
          _rebuild = true;
        }
      }
    } finally {
      _visiting = false;
    }
  }
}
