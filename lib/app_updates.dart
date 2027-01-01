import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'l10n/strings.dart';

/// The native side owns the manifest, download and installer. Dart never passes
/// a URL, local path, identity, login or player data across this channel.
class AppUpdates {
  static const _channel = MethodChannel('vistokrat/updates');
  AppUpdates({bool? android}) : supported = android ?? (!kIsWeb && Platform.isAndroid);
  final bool supported;

  _Release? _known;
  Future<_Release?>? _request;
  bool _presenting = false;
  bool _offered = false;
  DateTime? _lastSuccess;

  Future<_Release?> _fetch() async {
    // Android invalidates its installation ticket at the start of each check.
    // Retain restrictions on online play, never a stale download action.
    _lastSuccess = null;
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>('check')
          .timeout(const Duration(seconds: 9));
      if (result == null) return null;
      final release = _Release.parse(result);
      _known = release;
      _lastSuccess = DateTime.now();
      return release;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    } on TimeoutException {
      return null;
    } on FormatException {
      return null;
    } finally {
      _request = null;
    }
  }

  Future<_Release?> _check() => _request ??= _fetch();

  Future<void> start(BuildContext context, bool Function() onMenu) async {
    if (!supported) return;
    await _check();
    if (context.mounted && onMenu()) await offer(context);
  }

  Future<void> offer(BuildContext context) async {
    final release = _known;
    if (_offered || _presenting || _lastSuccess == null || release == null ||
        !release.available || !release.publicBuild ||
        ModalRoute.of(context)?.isCurrent != true ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _offered = true;
    await _show(context, release);
  }

  Future<void> manual(BuildContext context) async {
    if (_presenting) return;
    final result = await _check();
    if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (result != null) _offered = true;
    unawaited(_show(context, result));
  }

  /// A failed check cannot open an already blocked online entry. With no
  /// status at all the game's own HTTPS compatibility handshake still applies.
  Future<bool> allowOnline(BuildContext context) async {
    if (!supported) return true;
    final checked = _lastSuccess;
    if (checked == null || DateTime.now().difference(checked) > const Duration(minutes: 5)) {
      await _check();
    }
    if (!context.mounted) return false;
    final status = _known;
    if (status == null || (!status.required && !status.maintenance)) return true;
    await _show(context, _lastSuccess == null ? null : status);
    return false;
  }

  Future<void> _show(BuildContext context, _Release? release) async {
    if (_presenting) return;
    _presenting = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _UpdateDialog(release),
      );
    } finally {
      _presenting = false;
    }
  }
}

class _Release {
  const _Release(this.latest, this.available, this.required, this.maintenance, this.publicBuild);
  final String latest;
  final bool available, required, maintenance, publicBuild;

  factory _Release.parse(Map<String, dynamic> info) {
    final latest = info['latest'];
    final build = info['build'];
    final current = info['current'];
    final minimum = info['minimum'];
    final maintenance = info['maintenance'];
    final publicBuild = info['publicBuild'];
    if (latest is! String || !RegExp(r'^(?:0|[1-9][0-9]{0,8})(?:[.](?:0|[1-9][0-9]{0,8})){2}$').hasMatch(latest) ||
        build is! int || current is! int || minimum is! int || maintenance is! bool ||
        publicBuild is! bool || minimum < 1 || current < 1 || build < minimum ||
        info['available'] != (current < build) || info['required'] != (current < minimum)) {
      throw const FormatException('Inconsistent release metadata');
    }
    return _Release('$latest+$build', current < build, current < minimum, maintenance, publicBuild);
  }
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog(this.release);
  final _Release? release;
  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool busy = false;
  String? feedback;

  Future<void> cancel() async {
    try {
      await AppUpdates._channel.invokeMethod<bool>('cancel');
    } on PlatformException {
      if (mounted) setState(() => feedback = 'updates_invalid');
    }
  }

  Future<void> install() async {
    if (busy) return;
    setState(() { busy = true; feedback = null; });
    String message;
    try {
      final result = await AppUpdates._channel.invokeMethod<String>('install');
      if (!mounted) return;
      if (result == 'installer') {
        setState(() => busy = false);
        Navigator.pop(context);
        return;
      }
      message = result == 'permission' ? 'updates_permission' : 'updates_invalid';
    } on PlatformException catch (error) {
      if (error.code == 'cancelled') {
        if (mounted) Navigator.pop(context);
        return;
      }
      message = error.code == 'network' ? 'updates_network' : 'updates_invalid';
    } on MissingPluginException {
      message = 'updates_invalid';
    }
    if (mounted) setState(() { busy = false; feedback = message; });
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.release;
    final available = status?.available == true;
    final title = status == null ? 'updates_unavailable' :
      available ? 'updates_found' : status.maintenance ? 'updates_service' : 'updates_current';
    return PopScope(canPop: !busy, child: AlertDialog(
      scrollable: true,
      icon: Icon(available ? Icons.system_update_alt : Icons.info_outline),
      title: Text(msgText(title)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (status == null) Text(msgText('updates_network')),
          if (available) Text(msgText(status!.publicBuild ? 'updates_offer' : 'updates_lab', [status.latest])),
          if (status?.maintenance == true) Text(msgText('updates_maintenance')),
          if (status?.required == true) Text(msgText('updates_required')),
          if (busy) ...[
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(msgText('updates_loading')),
          ],
          if (feedback != null) ...[
            const SizedBox(height: 12),
            Text(msgText(feedback!), style: const TextStyle(color: Color(0xffffda9c))),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: busy ? cancel : () => Navigator.pop(context),
          child: Text(msgText(busy ? 'updates_cancel' : available ? 'updates_later' : 'updates_close'))),
        if (available && status!.publicBuild) FilledButton.icon(
          onPressed: busy ? null : install, icon: const Icon(Icons.download_rounded),
          label: Text(msgText('updates_install')),
        ),
      ],
    ));
  }
}

class UpdateButton extends StatefulWidget {
  const UpdateButton({super.key, required this.updates});
  final AppUpdates updates;
  @override
  State<UpdateButton> createState() => _UpdateButtonState();
}

class _UpdateButtonState extends State<UpdateButton> {
  bool checking = false;
  Future<void> check() async {
    if (checking) return;
    setState(() => checking = true);
    try {
      await widget.updates.manual(context);
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }
  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: checking ? null : check,
    icon: checking ? const SizedBox.square(dimension: 18,
      child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.system_update_alt),
    label: Text(msgText(checking ? 'updates_checking' : 'updates_check')),
  );
}
