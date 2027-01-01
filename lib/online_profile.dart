part of 'online.dart';

Future<void> showOnlineProfile(BuildContext context, OnlinePlayer player) =>
    _openProfile(context,player,null);

Future<void> _openProfile(BuildContext context, OnlinePlayer player, _Contacts? contacts) =>
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => _OnlineProfile(player,contacts),
    ));

class _OnlineProfile extends StatefulWidget {
  const _OnlineProfile(this.player,this.contacts);
  final OnlinePlayer player;
  final _Contacts? contacts;
  @override
  State<_OnlineProfile> createState() => _OnlineProfileState();
}

class _OnlineProfileState extends State<_OnlineProfile> {
  final _name = TextEditingController();
  late final _Contacts _contacts;
  bool busy = true;
  String? problem;
  bool editing = false;

  @override
  void initState() {
    super.initState();
    _contacts = widget.contacts ?? _Contacts(widget.player);
    _load();
  }

  @override
  void dispose() {
    if (widget.contacts == null) _contacts.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _load({String? nick}) async {
    setState(() { busy = true; problem = null; });
    try {
      if (widget.contacts == null && nick == null && !widget.player.api.connected) {
        await widget.player.api.checkService();
        if (!mounted) return;
      }
      final current = await widget.player.refresh(nick:nick);
      if (!mounted) return;
      _contacts.start(current);
      _name.text = current?.nick ?? '';
      editing = current == null;
      if (nick != null) FocusScope.of(context).unfocus();
    } on OnlineError catch (e) {
      problem = gameTerm(e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.player.summary;
    final locked = widget.player.api.connected || widget.player.searching;
    return Scaffold(
      appBar: AppBar(title:Text(msgText('online_profile_001'),style:header)),
      body:Stack(fit:StackFit.expand,children:[
        const CustomPaint(painter:Felt(ornament:false)),
        SafeArea(child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(20,18,20,36),
          child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:440),
            child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              if (busy) const LinearProgressIndicator(),
              if (problem != null) ...[
                Text(problem!,style:const TextStyle(color:Color(0xffffb3ac))),
                if (!editing) TextButton(onPressed:busy ? null : ()=>_load(),child:Text(msgText('application_017'))),
              ],
              if (editing) ...[
                const SizedBox(height:12),
                Center(child:ProfileSeal(name:current?.nick ?? 'V',side:76)),
                const SizedBox(height:14),
                Text(current == null ? msgText('online_profile_002') : msgText('online_profile_003'),style:header),
                const SizedBox(height:12),
                TextField(controller:_name,enabled:!busy,maxLength:16,
                  key:const Key('player-nick'),
                  decoration:InputDecoration(labelText:msgText('online_profile_004'),hintText:msgText('online_profile_005')),
                  onChanged:(_)=>setState(()=>problem=null)),
                Text(msgText('online_profile_006'),style:_small),
                const SizedBox(height:22),
                FilledButton(onPressed:busy || !validNickname(_name.text.trim()) ? null :
                  ()=>_load(nick:_name.text.trim()),
                  child:Text(current == null ? msgText('online_match_003') : msgText('online_profile_007'))),
                if(current != null) TextButton(onPressed:busy ? null : ()=>setState(() {
                  _name.text=current.nick; editing=false; problem=null;
                }),child:Text(msgText('application_046'))),
              ] else if (current != null) ...[
                _ProfileHeading(current),
                if (_contacts.myId != null) ...[
                  const SizedBox(height:12),
                  _FriendsButton(_contacts),
                ],
                if (!locked) TextButton.icon(icon:const Icon(Icons.edit_outlined,size:17),
                  onPressed:busy ? null : ()=>setState(()=>editing=true),label:Text(msgText('online_profile_008')))
                else Text(msgText('online_profile_009'),style:_small),
                const SizedBox(height:16),
                Text(msgText('online_profile_010'),style:header),
                const SizedBox(height:10),
                _ResultCard(msgText('online_match_032'),Icons.smart_toy_outlined,current.practice,msgText('online_profile_011')),
                _ResultCard(msgText('online_match_034'),Icons.people_alt_outlined,current.friendly,msgText('online_profile_012')),
                const SizedBox(height:8),
                Text(msgText('online_profile_013'), style:_small),
              ],
              const SizedBox(height:16),
              Text(msgText('online_profile_014'),style:_small),
            ]),
          )),
        )),
      ]),
    );
  }
}

class _ProfileHeading extends StatelessWidget {
  const _ProfileHeading(this.player);
  final PlayerSummary player;

  @override
  Widget build(BuildContext context) => ClayPlate(radius:26,child:Padding(
    padding:const EdgeInsets.fromLTRB(14,14,14,12),
    child:Column(children:[
      ProfileSeal(name:player.nick,side:92),
      const SizedBox(height:6),
      Text(player.nick,style:header.copyWith(fontSize:24),textAlign:TextAlign.center),
      const SizedBox(height:6),
      DecoratedBox(decoration:claySurface(radius:14,inset:true),
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:14,vertical:5),
          child:SelectableText('ID · ${player.id}',style:_small,textAlign:TextAlign.center))),
      const SizedBox(height:18),
      const Divider(height:1,color:Color(0x335da593)),
      const SizedBox(height:10),
      Text(msgText('online_profile_015'),style:_small),
      const SizedBox(height:10),
      Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Expanded(child:ProfileMetric(Icons.emoji_events_rounded,'${player.ranked.points}',msgText('online_profile_016'))),
        Expanded(child:ProfileMetric(Icons.style_rounded,'${player.ranked.played}',msgText('menu_003'))),
        Expanded(child:ProfileMetric(Icons.star_rounded,'${player.ranked.wins}',msgText('online_profile_017'))),
      ]),
    ]),
  ));
}

class _ResultCard extends StatelessWidget {
  const _ResultCard(this.title, this.icon, this.results, this.caption);
  final String title, caption;
  final IconData icon;
  final PlayerResults results;
  @override
  Widget build(BuildContext context) => Container(
    margin:const EdgeInsets.only(bottom:12),
    padding:const EdgeInsets.all(16),
    decoration:claySurface(radius:18),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        Icon(icon,size:22,color:brass),const SizedBox(width:10),
        Expanded(child:Text(title,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:17,color:ivory))),
        Text('${results.points}',style:const TextStyle(color:brass,fontSize:22,fontWeight:FontWeight.w800)),
      ]),
      const SizedBox(height:5),Text(caption,style:_small),
      const SizedBox(height:10),
      Text(msgText('online_profile_018', [results.played, results.wins]),style:const TextStyle(color:ivory)),
    ]),
  );
}
