import 'package:material_ui/material_ui.dart';

import 'clay.dart';
import 'clay_plate.dart';
import 'deck.dart' show brass, green, ivory;
import 'l10n/catalog.dart';

/// The caller owns the saved value, including any pending or failed write.
class LanguageMenu extends StatefulWidget {
  const LanguageMenu({super.key, required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String>? onChanged;

  @override
  State<LanguageMenu> createState() => _LanguageMenuState();
}

class _LanguageMenuState extends State<LanguageMenu> {
  bool _open = false;

  void _close() => setState(() => _open = false);

  @override
  Widget build(BuildContext context) {
    final label = msgText('lang');
    final name = languageNames[widget.value]!;
    final enabled = widget.onChanged != null;
    return ClayPlate(
      radius: 18,
      child: LayoutBuilder(
        builder: (context, box) => MergeSemantics(
          key: const Key('language-menu'),
          child: PopupMenuButton<String>(
            enabled: enabled,
            tooltip: '',
            position: PopupMenuPosition.under,
            offset: const Offset(0, 6),
            constraints: BoxConstraints.tightFor(width: box.maxWidth),
            color: green,
            shadowColor: Theme.of(context).cardTheme.shadowColor,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: brass.withValues(alpha: .5)),
            ),
            onOpened: () => setState(() => _open = true),
            onCanceled: _close,
            onSelected: (code) {
              _close();
              if (code != widget.value) widget.onChanged?.call(code);
            },
            itemBuilder: (_) => [
              for (final language in languageNames.entries)
                _option(language.key, language.value),
            ],
            child: Semantics(
              label: label,
              value: name,
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(spacing: 10, children: [
                  ClayEmblem(Icons.language_rounded, muted: !enabled),
                  Expanded(
                    child: Wrap(
                      spacing: 10,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(label, style: const TextStyle(
                          color: brass, fontWeight: FontWeight.w700,
                        )),
                        Text(name, style: const TextStyle(
                          color: ivory, fontSize: 16, fontWeight: FontWeight.w800,
                        )),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: _open ? .5 : 0,
                    duration: const Duration(milliseconds: 160),
                    child: const Icon(Icons.expand_more_rounded, color: brass),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  PopupMenuItem<String> _option(String code, String name) {
    final selected = widget.value == code;
    return PopupMenuItem<String>(
      key: Key('language-$code'),
      value: code,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Semantics(
        selected: selected,
        child: Container(
          decoration: selected ? clayPearl(radius: 12) : null,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(spacing: 10, children: [
            Expanded(child: Text(name, style: TextStyle(
              color: selected ? green : ivory,
              fontSize: 16,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            ))),
            if (selected) const Icon(Icons.check_rounded, color: green),
          ]),
        ),
      ),
    );
  }
}
