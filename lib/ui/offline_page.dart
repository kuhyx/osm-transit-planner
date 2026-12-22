import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/strings.dart';

/// Download, update and delete what the app needs without the internet.
class OfflinePage extends StatefulWidget {
  const new({required this.downloads, super.key});

  final Downloads downloads;

  @override
  State<OfflinePage> createState() => _OfflinePageState();
}

class _OfflinePageState extends State<OfflinePage> {
  Downloads get _downloads => widget.downloads;

  @override
  void initState() {
    super.initState();
    if (_downloads.progress != null) return;
    // Not at once: the map listens too, and may not change during a build.
    unawaited(Future.microtask(_downloads.check));
  }

  Widget _action(S s) {
    if (_downloads.progress case (:final done, :final all)) {
      return Column(
        spacing: 8,
        children: [
          LinearProgressIndicator(value: done / all),
          Text(s.progress(done, all)),
          TextButton(onPressed: _downloads.cancel, child: Text(s.cancel)),
        ],
      );
    }
    if (_downloads.failed) {
      return Column(
        spacing: 8,
        children: [
          Text(s.failed),
          FilledButton.tonal(
            onPressed: () => unawaited(_retry()),
            child: Text(s.retry),
          ),
        ],
      );
    }
    final size = Downloads.sizeOf(_downloads.outdated.values);
    if (size == 0) return const SizedBox.shrink();
    return FilledButton.icon(
      onPressed: () => unawaited(_downloads.download()),
      icon: const Icon(Icons.download),
      label: Text(
        _downloads.installed.isEmpty ? s.download(size) : s.update(size),
      ),
    );
  }

  Future<void> _retry() async {
    await _downloads.check();
    if (!_downloads.failed) await _downloads.download();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.offlineTitle)),
      body: ListenableBuilder(
        listenable: _downloads,
        builder: (context, _) {
          final installed = _downloads.installed;
          final until = installed[OfflinePart.timetable]?.until;
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(s.offlineAbout),
              const SizedBox(height: 16),
              if (installed.isNotEmpty)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.offline_pin_outlined),
                  title: Text(s.onDevice(Downloads.sizeOf(installed.values))),
                  subtitle: until == null ? null : Text(s.validUntil(until)),
                  trailing: IconButton(
                    tooltip: s.delete,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: _downloads.delete,
                  ),
                ),
              _action(s),
              const SizedBox(height: 24),
              Text(
                s.offlineSources,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          );
        },
      ),
    );
  }
}
