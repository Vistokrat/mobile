part of 'online.dart';

const _coral = Color(0xffffb3ac);
const _mint = Color(0xff9be3bc);

class _FriendsPage extends StatefulWidget {
  const _FriendsPage(this.contacts,{this.target});
  final _Contacts contacts;
  final PlayerSummary? target;

  @override
  State<_FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<_FriendsPage> {
  final _input = TextEditingController();
  _Contacts get contacts => widget.contacts;
  bool _adding = false;
  bool _invalid = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    unawaited(contacts.refresh());
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _act(String op, {String? peer, String? nick}) async {
    if (contacts.changing || !contacts.active) return;
    if (op == 'block' || op == 'remove') {
      final consent = await showDialog<bool>(
        context: context,
        builder:(dialog) => AlertDialog(
          title: Text(msgText(op=='block'?'friendsBlock':'friendsRemove')),
          content: Text(msgText(op=='block'?'friendsBlockNote':'friendsRemoveNote',[nick ?? peer])),
          actions:[
            TextButton(onPressed:()=>Navigator.pop(dialog,false),
                child:Text(msgText('friendsCancelAction'))),
            TextButton(onPressed:()=>Navigator.pop(dialog,true),
                key: const Key('friends-confirm'),
                child:Text(msgText(op=='block'?'friendsBlock':'friendsRemove'),
                    style:const TextStyle(color:_coral))),
          ],
        ),
      );
      if (!mounted || consent != true) return;
    }
    setState(() => _notice=null);
    final done = await contacts.refresh(action:op,peer:peer);
    if (!mounted) return;
    if (done && op=='request') {
      _input.clear();
      FocusScope.of(context).unfocus();
      setState(() { _adding=false; _notice=msgText('friendsSent'); });
    }
  }

  Future<void> _chat(FriendContact person) async {
    if (contacts.changing || !contacts.active) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => _DirectChat(contacts,person),
    ));
    if (mounted) unawaited(contacts.refresh());
  }

  void _sendID() {
    final id = _input.text.trim().toUpperCase();
    if (!validPublicId(id) || id == contacts.myId) {
      setState(()=>_invalid=true);
      return;
    }
    unawaited(_act('request',peer:id));
  }

  Future<void> _copy() async {
    final id = contacts.myId;
    if (id == null) return;
    try {
      await Clipboard.setData(ClipboardData(text:id));
      if (mounted) setState(()=>_notice=msgText('friendsCopied'));
    } on PlatformException {
      if (mounted) setState(()=>_notice=msgText('friendsErrors'));
    }
  }

  Widget _own() => DecoratedBox(
    decoration:claySurface(radius:22),
    child:Padding(padding:const EdgeInsets.fromLTRB(16,12,10,12),child:Column(
      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(msgText('friendsOwn'),style:_small),
            Text(contacts.myId!,style:const TextStyle(
                fontWeight:FontWeight.w800,color:ivory,fontSize:17,letterSpacing:1)),
          ])),
          IconButton(onPressed:_copy,tooltip:msgText('friendsCopy'),
              icon:const Icon(Icons.copy_rounded,size:20,color:brass)),
        ]),
        const SizedBox(height:8),
        OutlinedButton.icon(
          key:const Key('friends-add'),
          icon:Icon(_adding ? Icons.close_rounded : Icons.person_add_alt_1_rounded,size:20),
          label:Text(msgText(_adding ? 'friendsCancelAction':'friendsAdd')),
          onPressed:contacts.changing?null:()=>setState(() {
            _adding=!_adding;
            _invalid=false;
            _notice=null;
          }),
        ),
        if (_adding) ...[
          const SizedBox(height:8),
          TextField(
            key:const Key('friend-id'),controller:_input,
            enabled:!contacts.changing,autofocus:true,
            textCapitalization:TextCapitalization.characters,
            autocorrect:false,enableSuggestions:false,enableIMEPersonalizedLearning:false,
            decoration:InputDecoration(labelText:msgText('friendsID'),
                errorText:_invalid ? msgText('friendsBadID') : null,errorMaxLines:3),
            onSubmitted:(_)=>_sendID(),
            onChanged:(_){if (_invalid) setState(()=>_invalid=false);},
          ),
          const SizedBox(height:10),
          FilledButton(onPressed:contacts.changing ? null : _sendID,
              key:const Key('friend-request'),child:Text(msgText('friendsRequest'))),
        ],
      ],
    )),
  );

  Widget _row(String id,String name,{FriendContact? row}) {
    final busy=contacts.changing;
    final kind=row?.relation;
    final mutual=row?.mutual==true;
    final blocked=kind=='blocked';
    final unread=row?.unread??0;
    final canChat=mutual && !busy;
    Widget option(String key,String action,{bool main=false}) {
      final press=busy?null:()=>_act(action,peer:id,nick:name);
      final label=Text(msgText(key));
      return main ? FilledButton(onPressed:press,child:label) :
          TextButton(onPressed:press,child:label);
    }
    return Padding(padding:const EdgeInsets.only(bottom:10),child:DecoratedBox(
      decoration:claySurface(radius:20),
      child:Padding(padding:const EdgeInsets.fromLTRB(12,10,6,10),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,
        children:[
          Row(children:[
            Expanded(child:Material(color:Colors.transparent,child:InkWell(
              key:Key('contact-$id'),
              borderRadius:BorderRadius.circular(14),
              onTap:canChat ? ()=>_chat(row!) : null,
              child:Row(children:[
                if (!blocked && MediaQuery.textScalerOf(context).scale(14)<20) ...[
                  ProfileSeal(name:name,side:42),
                  const SizedBox(width:10),
                ],
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(name,style:const TextStyle(color:ivory,fontSize:17,fontWeight:FontWeight.bold)),
                  if (!blocked) Text(id,style:_small.copyWith(fontSize:13)),
                  if (mutual) Text(_presenceText(row!.status),
                      style:_small.copyWith(color:row.status=='online'?_mint:null)),
                ])),
                if (unread>0)
                  Semantics(label:msgText('friendsUnread',[unread]),excludeSemantics:true,
                    child:DecoratedBox(decoration:BoxDecoration(
                      color:brass,borderRadius:BorderRadius.circular(18)),
                      child:Padding(padding:const EdgeInsets.symmetric(horizontal:8,vertical:3),
                        child:Text('$unread',style:const TextStyle(color:green,fontWeight:FontWeight.bold))))),
              ]),
            ))),
            if (!blocked)
              PopupMenuButton<String>(
                enabled:!busy,key:Key('contact-options-$id'),
                tooltip:msgText('friendsActions',[name]),
                icon:const Icon(Icons.more_vert_rounded,color:ivory),
                onSelected:(op)=>_act(op,peer:id,nick:name),
                itemBuilder:(_)=>[
                  if (mutual) PopupMenuItem(value:'remove',child:Text(msgText('friendsRemove'))),
                  PopupMenuItem(value:'block',child:Text(msgText('friendsBlock'),
                      style:const TextStyle(color:_coral))),
                ],
              ),
          ]),
          const SizedBox(height:4),
          Wrap(spacing:4,children:[
            if (kind==null) option('friendsAsk','request',main:true),
            if (kind=='outgoing') option('friendsCancel','cancel'),
            if (kind=='incoming') ...[
              option('friendsAccept','accept',main:true),
              option('friendsReject','decline'),
            ],
            if (blocked) option('friendsUnblock','unblock'),
            if (mutual) TextButton.icon(
              key:Key('chat-$id'),onPressed:canChat?()=>_chat(row!):null,
              icon:const Icon(Icons.chat_bubble_outline_rounded,size:17),
              label:Text(msgText('friendsWrite')),
            ),
          ]),
        ],
      )),
    ));
  }

  List<Widget> _group(FriendBook book,String type,String title) {
    final rows=book.contacts.where((p)=>p.relation==type && p.id!=widget.target?.id).toList();
    rows.sort((a,b) {
      final priority=b.unread.compareTo(a.unread);
      if (priority!=0) return priority;
      return (a.nick??a.id).compareTo(b.nick??b.id);
    });
    if (rows.isEmpty) return [];
    return [
      const SizedBox(height:20),
      Text(msgText(title),style:header),
      const SizedBox(height:10),
      for(final person in rows) _row(person.id,person.nick??person.id,row:person),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable:contacts,
    builder:(context,_) {
      final book=contacts.book;
      final target=widget.target;
      final selected=target==null?null:book?.find(target.id);
      return Scaffold(
        appBar:AppBar(
          title:Text(msgText('friendsTitle'),style:header),
          actions:[IconButton(onPressed:contacts.changing ? null : ()=>contacts.refresh(),
              tooltip:msgText('friendsUpdate'),icon:const Icon(Icons.refresh_rounded))],
        ),
        body:Stack(fit:StackFit.expand,children:[
          const CustomPaint(painter:Felt(ornament:false)),
          if (contacts.active) SafeArea(child:Align(alignment:Alignment.topCenter,
            child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:480),
              child:ListView(padding:const EdgeInsets.fromLTRB(16,12,16,30),children:[
                if (contacts.changing || (book==null && contacts.error==null))
                  const LinearProgressIndicator(),
                if (target!=null && book!=null) ...[
                  Text(msgText('friendsOther'),style:_small),
                  const SizedBox(height:8),
                  _row(target.id,selected?.nick??(selected?.relation=='blocked'?target.id:target.nick),row:selected),
                ],
                if (contacts.error case final issue?) ...[
                  Text(_socialProblem(issue),style:const TextStyle(color:_coral)),
                  TextButton(onPressed:()=>contacts.refresh(),child:Text(msgText('serviceRetry'))),
                ] else if (_notice!=null)
                  Padding(padding:const EdgeInsets.symmetric(vertical:8),
                    child:Semantics(liveRegion:true,child:Text(_notice!,style:_small.copyWith(color:_mint)))),
                if (book!=null) ...[
                  _own(),
                  ..._group(book,'incoming','friendsRequests'),
                  ..._group(book,'friend','friendsTitle'),
                  ..._group(book,'outgoing','friendsOutgoing'),
                  if (book.contacts.isEmpty && target==null && !_adding)
                    Padding(padding:const EdgeInsets.symmetric(vertical:28,horizontal:8),
                      child:Column(children:[
                        const Icon(Icons.people_outline_rounded,color:brass,size:38),
                        const SizedBox(height:10),
                        Text(msgText('friendsEmpty'),style:header,textAlign:TextAlign.center),
                        const SizedBox(height:6),
                        Text(msgText('friendsEmptyDetail'),style:_small,textAlign:TextAlign.center),
                      ])),
                  const Divider(color:Color(0x505da593),height:26),
                  ClaySwitchTile(
                    key:const Key('friends-presence'),
                    title:Text(msgText('friendsActivity')),
                    subtitle:Text(msgText('friendsExplain'),style:_small),
                    value:book.visible,
                    onChanged:contacts.changing?null:(show)=>_act(show?'show':'hide'),
                  ),
                  ..._group(book,'blocked','friendsBlocked'),
                ],
              ]),
            ),
          )),
        ]),
      );
    },
  );
}
