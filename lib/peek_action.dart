part of 'live_table.dart';

class _PeekAction extends StatelessWidget {
  const _PeekAction(this.status, this.turn, this.choose);
  final _Json status;
  final _Turn turn;
  final VoidCallback? choose;

  @override
  Widget build(BuildContext context) {
    final caught = status['caught'] == true;
    final id = status['card'] as int?;
    final seat = status['target'] as int?;
    final color = caught ? const Color(0xffffbdad) : brass;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Semantics(liveRegion: true, child: AnimatedSwitcher(
      duration: reduced ? Duration.zero : const Duration(milliseconds: 180),
      child: status['targets'] != null
        ? OutlinedButton(
            key: const Key('peek-choose'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              foregroundColor: brass,
              side: const BorderSide(color: Color(0x99e2be75)),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: choose,
            child: FittedBox(child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.visibility_outlined, size: 18),
              SizedBox(width: 6),
              Text(msgText('nearby_club_055')),
            ])),
          )
        : Container(
            key: Key(caught ? 'peek-caught' : 'peek-result'),
            constraints: const BoxConstraints(minHeight: 48),
            decoration: BoxDecoration(
              color: caught ? const Color(0xff502d29) : const Color(0xff0a352d),
              border: Border.all(color: color.withValues(alpha: .5)),
              borderRadius: BorderRadius.circular(14),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            child: Row(children: [
              if (id != null && seat != null) ...[
                ExcludeSemantics(child: CardModel(_card(id), width: 31, tilt: 0)),
                const SizedBox(width: 8),
                Expanded(child: Column(mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(turn.name(seat), style: _light.copyWith(fontSize: 12),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(_label(id), style: _gold),
                  ])),
              ] else ...[
                Icon(caught ? Icons.lock_outline : Icons.visibility_off_outlined,
                    color: color, size: 18),
                const SizedBox(width: 6),
                Expanded(child: Text(caught
                    ? msgText('peek_action_001')
                    : msgText('nearby_club_053'),
                  style: TextStyle(color: color, fontSize: 12, height: 1.15,
                      fontWeight: FontWeight.w600))),
              ],
            ]),
          ),
    ));
  }
}
