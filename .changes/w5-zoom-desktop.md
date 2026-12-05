### Zoom and desktop input

#### New

- `HtmlZoomConfig` controls wheel and keyboard zoom, smart double taps,
  zoom stops, animation duration and the optional accessibility control.
- `HtmlZoomController` exposes a `ValueListenable<HtmlZoomValue>`, bound
  and animation state, and methods to step zoom up and down. Hosts can bind
  `HtmlZoomIntent` to their own keyboard shortcuts.
- Ctrl+wheel, pointer scale signals and native trackpad pinches zoom around
  a focal point. Ctrl/Cmd+plus, minus and zero work when the message has
  focus. Arrow keys pan while the viewport can move in that direction.
- Diagonal touch drags pan the zoom and scroll the host viewport, with
  horizontal and vertical rails near either axis.
- `HtmlEmailScrollView` supports keyboard scrolling after a primary
  click. Set `keyboardScrolling: false` to use the host's bindings alone.
- Selectable glyphs show the I-beam cursor. Selection dragged over an
  edge can scroll a host vertical viewport or pan the zoom.

#### Changed

- `zoomTo` and `reset` return futures that complete on arrival or
  interruption. A zero-duration operation still takes effect immediately.
  Subclasses overriding either method must update the signature.
- Zoom panning follows the host scroll behavior's drag devices and fling
  thresholds. Mouse drags select by default. A new drag toward an edge can
  go to a host pager or the next horizontal scroller.
- Double taps animate, respect reduced motion and fit a qualifying block.
  Full-width text still uses the fixed double-tap scale. Set
  `smartDoubleTap: false` to always use it.
- Screen-reader pan actions reflect the edges. The optional adjustable
  zoom control reports percentages and steps between presets.

#### Fixed

- Zoom frames release transform layers at identity and reuse them while
  zoomed. A scale change only lays out the zoom box when its size changes.

Flutter's own horizontal overflow scroll view can consume Ctrl+Shift+wheel
before the zoom viewport. The block overflow scroller lets the event through.
