// The grid of a page: 12 columns, tiles placed by (x, y, w, h) in cells. What is not placed yet flows into the
// first free place; a tile that lands on others pushes them down.
import 'control.dart';
import 'json.dart';

class Placed {
  Placed(this.c, this.x, this.y, this.w, this.h);

  final Control c;
  int x, y, w, h;

  bool hits(int ox, int oy, int ow, int oh) =>
      x < ox + ow && ox < x + w && y < oy + oh && oy < y + h;

  bool overlaps(Placed o) => hits(o.x, o.y, o.w, o.h);
}

/// Where each control of the list is: as saved, the rest flowed into the first free place.
List<Placed> layoutOf(List<Control> list, (int, int) Function(Control) sizeOf) {
  final placed = <Placed>[];
  final rest = <Control>[];
  for (final c in list) {
    if (c.gw > 0 && c.gh > 0) {
      placed.add(Placed(c, c.gx, c.gy, c.gw, c.gh));
    } else {
      rest.add(c);
    }
  }
  for (final c in rest) {
    final (w, h) = sizeOf(c);
    var found = false;
    for (var y = 0; !found; y++) {
      for (var x = 0; x <= Control.gridColumns - w && !found; x++) {
        if (!placed.any((p) => p.hits(x, y, w, h))) {
          placed.add(Placed(c, x, y, w, h));
          found = true;
        }
      }
    }
  }
  return placed;
}

/// The ones in [fixed] stay; those they land on are pushed down.
void resolveLayout(List<Placed> items, List<Placed> fixed) {
  final rest = items.where((i) => !fixed.contains(i)).toList()
    ..sort((a, b) => a.y != b.y ? a.y.compareTo(b.y) : a.x.compareTo(b.x));
  final placed = List<Placed>.of(fixed);
  for (final it in rest) {
    var y = it.y;
    for (;;) {
      final at = placed.where((p) => p.hits(it.x, y, it.w, it.h)).firstOrNull;
      if (at == null) break;
      y = at.y + at.h;
    }
    it.y = y;
    placed.add(it);
  }
}

/// The first free place for a w x h tile on [items].
(int, int) freeSpot(List<Placed> items, int w, int h) {
  for (var y = 0; ; y++) {
    for (var x = 0; x <= Control.gridColumns - w; x++) {
      if (!items.any((p) => p.hits(x, y, w, h))) return (x, y);
    }
  }
}

int rowsOf(List<Placed> items) =>
    items.fold(1, (m, i) => i.y + i.h > m ? i.y + i.h : m);

/// A control key (`control/<key>`) from its name: letters and digits, lowercase.
String slug(String name) {
  final s = name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return s.isEmpty ? 'control' : (s.length > 40 ? s.substring(0, 40) : s);
}

/// Unique keys among the controls (a name used twice gets 2, 3...).
void keyAll(List<Control> controls) {
  final taken = <String>{};
  for (final c in controls) {
    final base = slug(c.name);
    var k = base, n = 2;
    while (taken.contains(k)) {
      k = '${base}_${n++}';
    }
    taken.add(k);
    c.key = k;
  }
}

/// Groups that hold themselves or are missing are put back on the page.
void tidyGroups(List<Control> controls) {
  final byId = {for (final c in controls) c.id: c};
  for (final c in controls) {
    if (c.group == 0) continue;
    final g = byId[c.group];
    if (g == null || !g.isGroup || g.id == c.id) {
      c.group = 0;
      continue;
    }
    var p = g, hops = 0;
    while (p.group != 0 && hops++ < 32) {
      if (p.group == c.id) {
        c.group = 0;
        break;
      }
      p = byId[p.group] ?? p;
      if (p.group == 0) break;
    }
  }
}

/// A page: a top-level Group, or the controls that are on no page (id 0).
class PageRef {
  const PageRef(this.id, this.name);
  final int id;
  final String name;
}

int topOf(Map<int, Control> byId, Control c) {
  var p = c.group, hops = 0;
  while (p != 0 && byId[p] != null && byId[p]!.group != 0 && hops++ < 32) {
    p = byId[p]!.group;
  }
  return p;
}

List<PageRef> pagesOf(List<Control> controls) {
  final tops = controls.where((c) => c.isGroup && c.group == 0).toList();
  final out = <PageRef>[];
  if (controls.any((c) => c.group == 0 && !c.isGroup)) {
    out.add(PageRef(0, tops.isNotEmpty ? 'Main' : 'Controls'));
  }
  for (final g in tops) {
    out.add(PageRef(g.id, g.name));
  }
  return out;
}

List<Control> pageItems(List<Control> controls, int page) {
  final byId = {for (final c in controls) c.id: c};
  return controls
      .where(
        (c) =>
            c.id != page &&
            (page == 0 ? c.group == 0 && !c.isGroup : topOf(byId, c) == page),
      )
      .toList();
}

/// A name for a copy: "Name 2", "Name 3"...
String uniqueName(String base, Iterable<String> taken) {
  final used = taken.toSet();
  if (!used.contains(base)) return base;
  var n = 2;
  while (used.contains('$base $n')) {
    n++;
  }
  return '$base $n';
}

typedef JsonList = List<Json>;
