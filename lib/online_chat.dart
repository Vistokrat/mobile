part of 'online.dart';

class _DirectChat extends StatefulWidget {
  const _DirectChat(this.contacts,this.person);
  final _Contacts contacts;
  final FriendContact person;
  @override
  State<_DirectChat> createState() => _DirectChatState();
}

class _DirectChatState extends State<_DirectChat> {
  final _editor=TextEditingController();
  final _scroll=ScrollController();
  _Contacts get contacts => widget.contacts;
  FriendContact? get person => contacts.book?.find(widget.person.id);
  Timer? _timer;
  ChatPage? _page;
  ChatDraft? _attempt;
  String? _problem;
  bool _sending=false;
  bool _revoked=false;
  bool _invalid=false;
  bool _reading=false;
  bool _away=false;
  int _revision=0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_scrollChanged);
    contacts.addListener(_changed);
    _changed();
  }

  bool get _permitted => contacts.active && !_revoked &&
      person?.mutual == true && person?.channel==widget.person.channel;

  void _changed() {
    if (!mounted || _revoked) return;
    if (!_permitted) {
      _timer?.cancel();
      ++_revision;
      setState(() {
        _reading=_sending=false;
        _page=null;
        if (contacts.active && contacts.book!=null) {
          _closeThread();
        }
      });
      return;
    }
    if (_page==null && !_reading && !_sending) unawaited(_exchange());
    setState(() {});
  }

  void _closeThread() {
    _page=null;
    _attempt=null;
    _revoked=true;
    _problem=null;
    _editor.clear();
  }

  @override
  void dispose() {
    ++_revision;
    _timer?.cancel();
    contacts.removeListener(_changed);
    _scroll.dispose();
    _editor.dispose();
    super.dispose();
  }

  void _scrollChanged() {
    if (!_scroll.hasClients) return;
    final away=_scroll.offset>32;
    if (_away != away) {
      setState(()=>_away=away);
      if (!away) _markAfterFrame();
    }
  }

  void _markAfterFrame() {
    final page=_page;
    if (page==null || page.unread==0 || page.lines.isEmpty) return;
    final last=page.lines.last.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_permitted || _away || _reading || _sending ||
          _page!=page || ModalRoute.of(context)?.isCurrent!=true ||
          !_scroll.hasClients || _scroll.offset>32) {
        return;
      }
      unawaited(_exchange(seen:last));
    });
  }

  void _send() {
    if (!_permitted || _sending) return;
    final text=_editor.text.trim();
    if (!validPrivateMessage(text)) {
      setState(()=>_invalid=true);
      return;
    }
    final pending=_attempt;
    final draft=pending?.text==text ? pending! : ChatDraft(text);
    _attempt=draft;
    unawaited(_exchange(draft:draft));
  }

  Future<void> _exchange({ChatDraft? draft,String? seen}) async {
    if (!_permitted || _sending || (draft==null && _reading)) return;
    _timer?.cancel();
    final revision=++_revision;
    final sending=draft!=null;
    _reading=!sending;
    if (sending) setState(() { _sending=true; _problem=null; _invalid=false; });
    bool current() => mounted && revision==_revision && _permitted;
    try {
      final result=await contacts.player.messages(widget.person,draft:draft,seen:seen);
      if (!current()) return;
      setState(() {
        _page=result;
        if (sending) {
          _editor.clear();
          _attempt=null;
        }
        if (_attempt==null) _problem=null;
      });
      if (sending && _scroll.hasClients) _scroll.jumpTo(0);
      if (seen!=null) unawaited(contacts.refresh());
      if (seen==null || result.lines.lastOrNull?.id!=seen) _markAfterFrame();
    } on OnlineError catch (fault) {
      if (!current()) return;
      if (const {'chat_unavailable','profile_missing','invalid_session','invalid_profile'}
          .contains(fault.code)) {
        setState(_closeThread);
        unawaited(contacts.refresh());
      } else {
        setState(() {
          // Don't leave cached private text visible after losing access.
          if (!sending || fault.transient || fault.code=='invalid_response') _page=null;
          // A failure on the retry says nothing about the initial write.
          // Keep the same request for the same draft until acknowledged.
          _problem = _attempt!=null && (fault.transient || fault.code=='invalid_response')
              ? msgText('chatUnsent') : _socialProblem(fault);
        });
      }
    } finally {
      if (mounted && revision==_revision) {
        setState(() { _reading=false; _sending=false; });
        if (_permitted) _timer=Timer(const Duration(seconds:3), _exchange);
      }
    }
  }

  void _privacy() {
    showDialog<void>(context:context,builder:(dialog)=>AlertDialog(
      scrollable:true,
      title:Text(msgText('chatInfo')),
      content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(msgText('chatPrivacy')),
        const SizedBox(height:12),
        Text(msgText('chatRetention')),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(dialog),child:Text(msgText('chatClose')))],
    ));
  }

  Widget _bubble(ChatLine line) {
    final mine=line.mine;
    final stamp=TimeOfDay.fromDateTime(line.time).format(context);
    return Align(alignment:mine?Alignment.centerRight:Alignment.centerLeft,
      child:FractionallySizedBox(widthFactor:.87,alignment:mine?Alignment.centerRight:Alignment.centerLeft,
        child:Align(alignment:mine?Alignment.centerRight:Alignment.centerLeft,
          child:Container(
            margin:const EdgeInsets.only(top:6),
            padding:const EdgeInsets.fromLTRB(13,9,13,6),
            decoration:BoxDecoration(
              color:mine ? const Color(0xfff6e5bb) : _panel,
              borderRadius:BorderRadius.only(
                topLeft:const Radius.circular(19),topRight:const Radius.circular(19),
                bottomLeft:Radius.circular(mine?19:5),bottomRight:Radius.circular(mine?5:19)),
              border:Border.all(color:mine?const Color(0xffedd398):const Color(0x505da593)),
            ),
            child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.end,
              children:[
                Text(line.text,style:TextStyle(color:mine?green:ivory,fontSize:16,height:1.28),
                    semanticsLabel:"${mine?msgText('chatMine'):widget.person.nick}. ${line.text}"),
                const SizedBox(height:3),
                Text(stamp,style:TextStyle(fontSize:12,
                    color:mine?const Color(0xff445c53):_small.color)),
              ]),
          ),
        ),
      ),
    );
  }

  Widget _history() {
    final page=_page;
    if (page==null) {
      return Center(child:_problem==null
        ? const CircularProgressIndicator()
        : TextButton(onPressed:_exchange,child:Text(msgText('serviceRetry'))));
    }
    final rows=page.lines.reversed.toList(growable:false);
    return Stack(children:[
      ListView.builder(
        key:const Key('chat-history'),
        reverse:true,controller:_scroll,
        padding:const EdgeInsets.fromLTRB(14,14,14,8),
        itemCount:rows.length+1,
        itemBuilder:(context,index) => index<rows.length ? _bubble(rows[index]) :
          Padding(padding:const EdgeInsets.fromLTRB(8,6,8,14),child:Column(children:[
            Text(msgText('chatPrivacy'),style:_small,textAlign:TextAlign.center),
            if (rows.isEmpty) ...[
              const SizedBox(height:20),
              Text(msgText('chatEmpty'),style:header,textAlign:TextAlign.center),
            ],
          ])),
      ),
      if (_away) Positioned(right:12,bottom:10,child:IconButton.filled(
        tooltip:msgText('chatBackLatest'),onPressed:()=>_scroll.jumpTo(0),
        icon:const Icon(Icons.arrow_downward_rounded))),
    ]);
  }

  Widget _composer() => SafeArea(top:false,minimum:const EdgeInsets.fromLTRB(12,6,12,10),
    child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      if (_invalid || _problem!=null)
        Text(_invalid ? msgText('chatPlain'):_problem!,style:_small.copyWith(color:_coral)),
      Row(children:[
        Expanded(child:TextField(
          key:const Key('chat-text'),
          controller:_editor,readOnly:_sending,
          enableIMEPersonalizedLearning:false,autocorrect:false,enableSuggestions:false,
          smartDashesType:SmartDashesType.disabled,smartQuotesType:SmartQuotesType.disabled,
          enableInteractiveSelection:false,
          maxLines:1,textInputAction:TextInputAction.send,
          decoration:InputDecoration(hintText:msgText('chatField'),isDense:true),
          onChanged:(text){
            if (_invalid || _problem!=null) setState(() { _invalid=false; _problem=null; });
          },
          onSubmitted:(_)=>_send(),
        )),
        const SizedBox(width:8),
        IconButton.filled(key:const Key('chat-send'),
          tooltip:msgText(_attempt!=null && !_sending?'chatAgain':'chatSend'),
          style:IconButton.styleFrom(minimumSize:const Size(48,48)),
          onPressed:_sending?null:_send,
          icon:_sending ? const SizedBox.square(dimension:18,
              child:CircularProgressIndicator(strokeWidth:2)) :
              Icon(_attempt!=null ? Icons.refresh_rounded : Icons.send_rounded)),
      ]),
    ]));

  @override
  Widget build(BuildContext context) {
    final current=person;
    final unavailable=_revoked || contacts.book==null;
    return Scaffold(
      appBar:AppBar(
        titleSpacing:0,
        title:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(_permitted ? current!.nick! : msgText('friendsTitle'),maxLines:1,
              overflow:TextOverflow.ellipsis,style:header.copyWith(fontSize:18)),
          if (_permitted) Text(_presenceText(current!.status),style:_small.copyWith(fontSize:12),
              maxLines:1,overflow:TextOverflow.ellipsis),
        ]),
        actions:[IconButton(onPressed:_privacy,icon:const Icon(Icons.info_outline_rounded),
            tooltip:msgText('chatInfo'))],
      ),
      body:Stack(fit:StackFit.expand,children:[
        const CustomPaint(painter:Felt(ornament:false)),
        if (contacts.active) SafeArea(bottom:false,child:
          unavailable ? Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),
            child:Column(mainAxisSize:MainAxisSize.min,children:[
              if (!_revoked && contacts.error==null) const CircularProgressIndicator()
              else Text(msgText(_revoked?'chatRevoked':'chatUnavailable'),style:_small,textAlign:TextAlign.center),
              if (!_revoked && contacts.error!=null)
                TextButton(onPressed:()=>contacts.refresh(),child:Text(msgText('serviceRetry'))),
              TextButton(onPressed:()=>Navigator.of(context).pop(),child:Text(msgText('chatBack'))),
            ])))
          : Column(children:[Expanded(child:_history()),_composer()]),
        ),
      ]),
    );
  }
}
