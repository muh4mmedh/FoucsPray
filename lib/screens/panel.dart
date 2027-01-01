import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../places.dart';
import '../quiet.dart';
import '../settings.dart';
import '../theme.dart';

/// Something the person has to know before the nearest place is any use.
class Trouble {
  const Trouble(
    this.title, {
    this.detail,
    this.icon = Icons.error_outline_rounded,
    this.actions = const [],
    this.busy = false,
  });

  final String title;
  final String? detail;
  final IconData icon;
  final List<(String, VoidCallback)> actions;
  final bool busy;
}

/// The sheet under the map. It shows one state at a time, most urgent first.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.religion,
    required this.mode,
    required this.status,
    required this.settings,
    required this.onRestore,
    required this.onQuietNow,
    required this.onDoNotDisturb,
    required this.onSetUp,
    required this.onDirections,
    required this.onSelect,
    required this.onDeselect,
    required this.onRemove,
    required this.onListOpen,
    required this.onSizing,
    this.trouble,
    this.selected,
    this.here,
    this.near = const [],
    this.listOpen = false,
    this.iPhone = false,
    this.maxHeight = double.infinity,
    this.maxListHeight = 420,
    this.onHeight,
  });

  final Religion religion;

  /// The mode really used, which is vibrate without Do Not Disturb access.
  final QuietMode mode;
  final QuietStatus? status;
  final AppSettings settings;
  final Trouble? trouble;

  /// The tapped place, carrying its own circle size.
  final Place? selected;
  final ({double lat, double lng})? here;

  /// The nearest places of the main religion, closest first.
  final List<Place> near;
  final bool listOpen;
  final bool iPhone;
  final double maxHeight;
  final double maxListHeight;

  final VoidCallback onRestore;
  final VoidCallback onQuietNow;
  final VoidCallback onDoNotDisturb;
  final VoidCallback onSetUp;
  final ValueChanged<Place> onDirections;
  final ValueChanged<Place> onSelect;
  final VoidCallback onDeselect;
  final ValueChanged<Place> onRemove;
  final ValueChanged<bool> onListOpen;

  /// The size under the finger, and null when it is let go.
  final void Function(Place, int?) onSizing;

  /// The height the panel is heading for.
  final ValueChanged<double>? onHeight;

  bool get _quiet => status?.quieted ?? false;
  bool get _inside => !_quiet && status?.insideName != null;

  /// Which state is showing.
  String get state {
    if (_quiet) return 'quiet';
    if (_inside) return 'inside';
    if (selected != null) return 'place';
    if (listOpen && near.isNotEmpty) return 'list';
    return 'home';
  }

  String? _distance(Place place) {
    final here = this.here;
    return here == null
        ? null
        : distanceText(distanceM(here.lat, here.lng, place.lat, place.lng));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final state = this.state;
    final (background, handle) = switch (state) {
      'quiet' => (colors.primary, colors.onPrimary.withValues(alpha: 0.3)),
      'inside' => (
        colors.primaryContainer,
        colors.onSurface.withValues(alpha: 0.15),
      ),
      _ => (colors.surfaceContainer, colors.outlineVariant),
    };
    final bottom = MediaQuery.paddingOf(context).bottom;
    final duration = motion(context);

    final content = switch (state) {
      'quiet' => _quietNow(context),
      'inside' => _arrived(context),
      'place' => _place(context, selected!),
      'list' => _List(panel: this),
      _ => _home(context),
    };

    var dragged = 0.0;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: (_) => dragged = 0,
      onVerticalDragUpdate: (d) => dragged += d.delta.dy,
      onVerticalDragEnd: (d) {
        final speed = d.primaryVelocity ?? 0;
        if (state == 'home' &&
            near.isNotEmpty &&
            (dragged < -40 || speed < -400)) {
          onListOpen(true);
        } else if (dragged > 40 || speed > 400) {
          if (state == 'list') onListOpen(false);
          if (state == 'place') onDeselect();
        }
      },
      child: AnimatedContainer(
        duration: duration,
        curve: Curves.easeOut,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: background,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(kPanelRadius),
          ),
          boxShadow: kPanelShadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: AnimatedSize(
            duration: duration,
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: _Measured(
              onHeight: onHeight,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: state == 'list' ? maxListHeight : maxHeight,
                ),
                child: Padding(
                  padding: EdgeInsets.only(
                    top: 10,
                    bottom: state == 'list'
                        ? 0
                        : (bottom + 12 < 30 ? 30 : bottom + 12),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: handle,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Flexible(
                        child: AnimatedSwitcher(
                          duration: duration,
                          switchInCurve: Curves.easeOut,
                          switchOutCurve: Curves.easeIn,
                          // The panel takes the new state's size at once; the
                          // old one only fades out over it.
                          layoutBuilder: (current, previous) => Stack(
                            children: [
                              for (final old in previous)
                                Positioned.fill(
                                  child: ExcludeSemantics(child: old),
                                ),
                              ?current,
                            ],
                          ),
                          child: KeyedSubtree(
                            key: ValueKey(
                              state == 'place' ? selected!.id : state,
                            ),
                            child: state == 'list'
                                ? content
                                : SingleChildScrollView(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 20,
                                    ),
                                    child: content,
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _quietNow(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final on = colors.onPrimary;
    final soft = on.withValues(alpha: quietSoft);
    final name = status!.insideName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          container: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (name != null)
                Text(
                  'You are at $name',
                  style: theme.textTheme.labelMedium!.copyWith(color: soft),
                ),
              const SizedBox(height: 2),
              Text(switch (mode) {
                QuietMode.vibrate => 'Your phone is on vibrate',
                QuietMode.silent => 'Your phone is on silent',
                QuietMode.dnd => 'Do Not Disturb is on',
              }, style: theme.textTheme.displaySmall!.copyWith(color: on)),
              const SizedBox(height: 6),
              Text(
                'The sound comes back when you leave.',
                style: theme.textTheme.bodyLarge!.copyWith(
                  fontSize: 16,
                  color: soft,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: on,
            foregroundColor: colors.primary,
          ),
          onPressed: onRestore,
          icon: const Icon(Icons.volume_up_rounded),
          label: const Text('Turn sound back on', textAlign: TextAlign.center),
        ),
      ],
    );
  }

  /// Inside a place without having been quieted.
  Widget _arrived(BuildContext context) {
    final theme = Theme.of(context);
    final name = status!.insideName!;
    final reminder = status!.remind;
    final String title, detail;
    final actions = <Widget>[];
    title = reminder ? 'You are at $name' : "You're at $name";
    if (iPhone) {
      detail = reminder
          ? 'Your sound is on.'
          : 'Run your shortcut to turn on Do Not Disturb.';
      actions.addAll([
        FilledButton(
          onPressed: onDoNotDisturb,
          child: const Text(
            'Turn on Do Not Disturb',
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: onSetUp,
          child: const Text('Set up the shortcut'),
        ),
      ]);
    } else if (reminder) {
      detail = 'Your sound is on.';
      actions.add(
        FilledButton.icon(
          onPressed: onQuietNow,
          icon: const Icon(Icons.notifications_off_rounded),
          label: const Text(
            'Go quiet until I leave',
            textAlign: TextAlign.center,
          ),
        ),
      );
    } else {
      detail = 'Your sound is left as it is.';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          container: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: theme.textTheme.headlineSmall),
              const SizedBox(height: 6),
              Text(detail, style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
        if (actions.isNotEmpty) const SizedBox(height: 18),
        ...actions,
      ],
    );
  }

  Widget _place(BuildContext context, Place place) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final distance = _distance(place);
    final kind = place.isCustom
        ? '${place.religion.singular}, added by you'
        : place.religion.singular;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                container: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      distance == null ? kind : '$kind · $distance',
                      style: text.labelMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(place.title, style: text.headlineSmall),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Close',
              style: IconButton.styleFrom(minimumSize: const Size.square(48)),
              onPressed: onDeselect,
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: () => onDirections(place),
          icon: const Icon(Icons.directions_rounded),
          label: const Text('Directions'),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Go quiet here'),
          value: !settings.offIds.contains(place.id),
          onChanged: (on) => settings.offIds = on
              ? settings.offIds.difference({place.id})
              : settings.offIds.union({place.id}),
        ),
        const Divider(),
        const SizedBox(height: 12),
        _CircleSize(
          key: ValueKey(place.id),
          place: place,
          settings: settings,
          onSizing: onSizing,
        ),
        if (place.isCustom) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => onRemove(place),
            icon: const Icon(Icons.delete_outline_rounded),
            label: const Text('Remove'),
          ),
        ],
      ],
    );
  }

  Widget _home(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final colors = theme.colorScheme;
    final trouble = this.trouble;
    final first = near.isEmpty ? null : near.first;
    // Side by side there is no room for large text.
    final large = MediaQuery.textScalerOf(context).scale(10) > 13;

    if (trouble != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            container: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!large) ...[
                  SizedBox.square(
                    dimension: 28,
                    child: trouble.busy
                        ? Padding(
                            padding: const EdgeInsets.all(3),
                            child: CircularProgressIndicator(
                              strokeWidth: 3,
                              // A still ring when motion is reduced.
                              value: MediaQuery.disableAnimationsOf(context)
                                  ? 0.7
                                  : null,
                            ),
                          )
                        : Icon(trouble.icon, size: 28, color: colors.primary),
                  ),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(trouble.title, style: text.titleLarge),
                      if (trouble.detail != null) ...[
                        const SizedBox(height: 4),
                        Text(trouble.detail!, style: text.bodyMedium),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          for (final (index, (label, action)) in trouble.actions.indexed) ...[
            SizedBox(height: index == 0 ? 18 : 8),
            index == 0
                ? FilledButton(
                    onPressed: action,
                    child: Text(label, textAlign: TextAlign.center),
                  )
                : TextButton(onPressed: action, child: Text(label)),
          ],
          if (first != null && here != null) ...[
            const SizedBox(height: 16),
            const Divider(),
            _PlaceRow(
              place: first,
              kicker: 'Nearest ${religion.noun}',
              distance: _distance(first),
              onTap: () => onSelect(first),
            ),
          ],
        ],
      );
    }
    // The places load before the panel can be without a nearest one.
    if (first == null) return const SizedBox.shrink();

    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Nearest ${religion.noun}', style: text.labelMedium),
        const SizedBox(height: 2),
        Text(first.title, style: text.headlineSmall),
      ],
    );
    final distance = Text(
      _distance(first)!,
      style: text.headlineSmall!.copyWith(color: colors.primary),
    );
    final directions = FilledButton.icon(
      onPressed: () => onDirections(first),
      icon: const Icon(Icons.directions_rounded),
      label: const Text('Directions'),
    );
    final more = FilledButton.tonalIcon(
      onPressed: () => onListOpen(true),
      icon: const Icon(Icons.format_list_bulleted_rounded),
      label: const Text('More nearby', textAlign: TextAlign.center),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          container: true,
          child: large
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [name, distance],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: name),
                    const SizedBox(width: kGap),
                    distance,
                  ],
                ),
        ),
        const SizedBox(height: 18),
        if (large) ...[
          directions,
          const SizedBox(height: 10),
          more,
        ] else
          Row(
            children: [
              Expanded(child: directions),
              const SizedBox(width: 10),
              Expanded(child: more),
            ],
          ),
      ],
    );
  }
}

/// A place in a list: tile, name, distance.
class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    required this.place,
    required this.distance,
    required this.onTap,
    this.kicker,
    this.off = false,
  });

  final Place place;
  final String? distance;
  final String? kicker;
  final bool off;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final colors = theme.colorScheme;
    final large = MediaQuery.textScalerOf(context).scale(10) > 13;
    final away = distance == null
        ? null
        : Text(distance!, style: text.titleSmall);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            if (!large) ...[
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(kTileRadius),
                ),
                child: Icon(place.religion.icon, color: colors.primary),
              ),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (kicker != null) Text(kicker!, style: text.labelMedium),
                  Text(place.title, style: text.titleMedium),
                  if (off) Text('Off', style: text.labelMedium),
                  if (large) ?away,
                ],
              ),
            ),
            if (!large && away != null) ...[const SizedBox(width: 12), away],
          ],
        ),
      ),
    );
  }
}

/// The places near the person. Pulling down at the top closes it.
class _List extends StatelessWidget {
  const _List({required this.panel});

  final Panel panel;

  @override
  Widget build(BuildContext context) {
    var pulled = 0.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  liveRegion: true,
                  child: Text(
                    '${panel.religion.title} near you',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                style: IconButton.styleFrom(minimumSize: const Size.square(48)),
                onPressed: () => panel.onListOpen(false),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        Flexible(
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n is ScrollStartNotification) pulled = 0;
              if (n is OverscrollNotification &&
                  n.dragDetails != null &&
                  n.overscroll < 0) {
                pulled -= n.overscroll;
              }
              if (n is ScrollEndNotification && pulled > 40) {
                pulled = 0;
                panel.onListOpen(false);
              }
              return false;
            },
            child: ListView.builder(
              physics: const ClampingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                20,
                0,
                20,
                MediaQuery.paddingOf(context).bottom + 12,
              ),
              itemCount: panel.near.length,
              itemBuilder: (context, index) {
                final place = panel.near[index];
                return Column(
                  children: [
                    const Divider(),
                    _PlaceRow(
                      place: place,
                      distance: panel._distance(place),
                      off: panel.settings.offIds.contains(place.id),
                      onTap: () => panel.onSelect(place),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// The slider for one place's circle. The map follows the finger; the size is
/// saved when it is let go.
class _CircleSize extends StatefulWidget {
  const _CircleSize({
    super.key,
    required this.place,
    required this.settings,
    required this.onSizing,
  });

  final Place place;
  final AppSettings settings;
  final void Function(Place, int?) onSizing;

  @override
  State<_CircleSize> createState() => _CircleSizeState();
}

class _CircleSizeState extends State<_CircleSize> {
  int? _dragged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final settings = widget.settings;
    final min = settings.minRadius;
    final metres = _dragged ?? settings.radiusOf(widget.place);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('Circle size', style: text.titleMedium)),
            Text(
              '$metres m',
              style: text.titleMedium!.copyWith(
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ],
        ),
        Slider(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          min: min.toDouble(),
          max: maxRadius.toDouble(),
          divisions: (maxRadius - min) ~/ radiusStep,
          value: metres.clamp(min, maxRadius).toDouble(),
          semanticFormatterCallback: (v) => '${v.round()} metres',
          onChanged: (v) {
            setState(() => _dragged = v.round());
            widget.onSizing(widget.place, v.round());
          },
          onChangeEnd: (v) {
            setState(() => _dragged = null);
            settings.setRadius(widget.place, v.round());
            widget.onSizing(widget.place, null);
          },
        ),
        if (metres < 100)
          Text('Small circles can miss you indoors.', style: text.bodyMedium),
      ],
    );
  }
}

/// Reports the height of its child after each layout that changes it.
class _Measured extends SingleChildRenderObjectWidget {
  const _Measured({required this.onHeight, super.child});

  final ValueChanged<double>? onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasured(onHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasured renderObject) =>
      renderObject.onHeight = onHeight;
}

class _RenderMeasured extends RenderProxyBox {
  _RenderMeasured(this.onHeight);

  ValueChanged<double>? onHeight;
  double? _last;

  @override
  void performLayout() {
    super.performLayout();
    final height = size.height;
    if (height == _last) return;
    _last = height;
    WidgetsBinding.instance.addPostFrameCallback((_) => onHeight?.call(height));
  }
}
