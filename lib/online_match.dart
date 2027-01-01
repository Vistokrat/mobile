part of 'online.dart';

extension _OnlineMatch on _OnlineRoomState {
  Future<void> _bootstrap() async {
    final player = widget.player!;
    final restoring = !api.connected;
    try {
      await player.restore();
      if (!mounted) return;
      if (restoring && !player.searching && !api.hasPendingAdmission) {
        await api.checkService();
        if (!mounted) return;
      }
      if (player.searching) {
        if (api.connected) {
          await player.poll();
        } else {
          _page = _Page.quick;
          _seats = player.capacity;
          _withBots = player.allowBots;
          _cancelling = player.cancelPending;
        }
      } else if (!api.connected && !api.hasPendingAdmission) {
        await player.recover();
        if (!api.connected && widget.invites?.value == null) {
          await player.refresh();
        }
      }
    } on OnlineError catch (e) {
      if (restoring && !api.connected && !player.searching && !api.hasPendingAdmission) {
        _entryFailure = e;
      } else {
        _formError = gameTerm(e.message);
      }
    } finally {
      _update(() { _preparing = false; });
    }
    if (!mounted || _entryFailure != null) return;
    _contacts?.start(player.summary);
    _onInvitation();
    if (restoring && api.connected) await _read();
    if (_searching) await _poll();
  }

  void _onInvitation() {
    final inbox = widget.invites;
    final code = inbox?.value;
    if (inbox == null || code == null || _preparing || _entryFailure != null ||
        !mounted || !_foreground) {
      return;
    }
    inbox.value = null;
    if (api.connected || api.hasPendingAdmission || _sending || _searching || ModalRoute.of(context)?.isCurrent != true) {
      _notice(msgText('online_match_001'));
      return;
    }
    _pendingInvite = code;
    unawaited(_acceptInvite());
  }

  Future<void> _acceptInvite() async {
    final code = _pendingInvite;
    if (code == null || _sending || api.connected || _searching) return;
    _update(() { _sending = true; _formError = null; _page = _Page.start; });
    try {
      await widget.player!.join(invite:code);
      _pendingInvite = null;
    } on OnlineError catch (e) {
      if (!e.transient) _pendingInvite = null;
      _formError = gameTerm(e.message);
    } finally {
      _update(() { _sending = false; });
    }
    if (mounted && api.connected) await _read();
  }

  Future<void> _share({bool revoke = false}) async {
    if (_sharing || !_canCancel || _sending) return;
    _update(() { _sharing = true; });
    try {
      if (revoke) {
        await api.revokeInvites();
        _linkIssued = false;
        if (mounted) _notice(msgText('online_match_002'));
      } else {
        final code = await api.invitation();
        if (!mounted || !_canCancel) return;
        _linkIssued = true;
        await widget.invites!.share(code);
      }
    } on OnlineError catch (e) {
      if (mounted) _notice(gameTerm(e.message));
    } finally {
      _update(() { _sharing = false; });
    }
  }

  Future<void> _startSearch() async {
    if (_sending || api.connected || _searching) return;
    _update(() { _sending = true; _formError = null; });
    try {
      await widget.player!.start(_seats, _withBots);
    } on OnlineError catch (e) {
      _formError = gameTerm(e.message);
    } finally {
      _update(() { _sending = false; });
    }
    if (mounted && _searching) await _poll();
  }

  Future<void> _cancelSearch() async {
    if (_cancelling || !_searching) return;
    _update(() { _cancelling = true; });
    _searchTimer?.cancel();
    if (!_polling) {
      await _poll();
      return;
    }
    try {
      await widget.player!.requestCancellation();
    } on OnlineError catch (e) {
      _update(() { _formError = gameTerm(e.message); _cancelling = false; });
    }
  }

  Future<void> _poll() async {
    if (!mounted || !_searching || _polling || !_foreground) return;
    _searchTimer?.cancel();
    _polling = true;
    final cancel = _cancelling || widget.player!.cancelPending;
    bool retry = true;
    try {
      await widget.player!.poll(cancel:cancel);
      if (!mounted) return;
      final refresh = cancel && !api.connected && !_searching && widget.player!.summary == null;
      _update(() {
        _formError = null;
        if (cancel && !api.connected) _page = _Page.start;
        if (refresh) _preparing = true;
      });
      if (refresh) await _reloadProfile();
    } on OnlineError catch (e) {
      _update(() { _formError = gameTerm(e.message); });
      retry = e.transient && !cancel;
    } finally {
      _polling = false;
    }
    if (!mounted) return;
    if (_cancelling && !cancel && _searching) {
      await _poll();
      return;
    }
    _update(() { _cancelling = false; });
    if (api.connected) {
      await _read();
    } else if (_searching && retry) {
      _searchTimer = Timer(const Duration(seconds:2),_poll);
    }
  }

  void _members(Data reply) {
    final members = onlineMembers(reply);
    _people = members.players;
    if (api.seat >= 0 && api.seat < _people.length) {
      _contacts?.start(_people[api.seat]);
    }
    _levels = members.levels;
    _rated = members.rated;
  }

  Future<void> _openPlayer() async {
    await _openProfile(context, widget.player!, _contacts);
    _update(() { _formError = null; });
  }

  Future<void> _reloadProfile() async {
    _update(() { _preparing = true; });
    try {
      await widget.player!.refresh();
      if (mounted) _contacts?.start(widget.player!.summary);
      _update(() { _profileUnavailable = false; _formError = null; });
    } on OnlineError catch (error) {
      _update(() { _profileUnavailable = true; _formError = gameTerm(error.message); });
    } finally {
      _update(() { _preparing = false; });
    }
  }

  Widget _unavailable(OnlineError error) => _column([
    const Icon(Icons.cloud_off_rounded, color:brass, size:54),
    const SizedBox(height:20),
    Text(msgText(const {'protocol_mismatch', 'server_incompatible', 'feature_mismatch',
        'update_required', 'rules_mismatch', 'engine_incompatible'}.contains(error.code)
        ? 'serviceVersion' : error.code == 'connection'
            ? 'serviceOffline' : 'serviceEntryFailed'),style:header,textAlign:TextAlign.center),
    const SizedBox(height:10),
    Text(error.code == 'connection' ? msgText('serviceOfflineHelp') : gameTerm(error.message),
        style:_small,textAlign:TextAlign.center),
    const SizedBox(height:24),
    _button(msgText('serviceRetry'), Icons.refresh_rounded, () {
      if (_preparing || _sending) return;
      _update(() { _preparing=true; _entryFailure=null; _formError=null; });
      unawaited(_bootstrap());
    }),
    const SizedBox(height:8),
    TextButton(onPressed:() {
      widget.invites?.value = null;
      Navigator.of(context).maybePop();
    },child:Text(msgText('serviceHome'))),
  ]);

  Widget _profileEntry() {
    if (_profileUnavailable) {
      return _column([
        if (_formError != null) Text(_formError!,style:_small),
        _button(msgText('online_043'),Icons.refresh,_reloadProfile),
      ]);
    }
    final player = widget.player!.summary;
    return _column([
      Material(color:_panel,borderRadius:BorderRadius.circular(20),child:InkWell(
        borderRadius:BorderRadius.circular(20),
        onTap:_sending ? null : _openPlayer,
        child:Padding(padding:const EdgeInsets.all(16),child:Row(children:[
          Expanded(child:player == null
            ? Row(children:[
                CircleAvatar(backgroundColor:brass,child:Icon(Icons.person_add_alt_1,color:green)),
                SizedBox(width:12),Expanded(child:Text(msgText('online_match_003'),style:TextStyle(color:ivory,fontSize:18,fontWeight:FontWeight.w700))),
              ])
            : _ProfileHeading(player)),
          const Icon(Icons.chevron_right_rounded,color:ivory),
        ])),
      )),
      if (player!=null && _contacts?.myId != null) ...[
        const SizedBox(height:10),
        _FriendsButton(_contacts!),
      ],
      const SizedBox(height:12),
      Text(player == null ? msgText('online_match_004') :
          msgText('online_match_005', [player.ranked.points, player.ranked.wins, player.ranked.played]),
          style:_small,textAlign:TextAlign.center),
      if (_formError != null) ...[
        const SizedBox(height:12),Text(_formError!,style:const TextStyle(color:Color(0xffffb3ac))),
        if (_pendingInvite != null) TextButton(onPressed:_sending?null:_acceptInvite,child:Text(msgText('online_043'))),
      ],
      const SizedBox(height:24),
      _button(_sending ? msgText('online_058') : msgText('online_014'),Icons.bolt_rounded,
        _sending ? null : ()=>_switch(_Page.quick)),
      const SizedBox(height:8),
      Text(msgText('online_match_006'),style:_small,textAlign:TextAlign.center),
      const SizedBox(height:28),
      Text(msgText('online_045'),style:header),
      const SizedBox(height:10),
      for(final item in [
        (_Page.create, Icons.add_circle_outline, msgText('online_047'),msgText('online_match_007')),
        (_Page.join, Icons.dialpad_rounded, msgText('online_013'),msgText('online_match_008')),
      ]) Padding(padding:const EdgeInsets.only(bottom:8),child:Material(
          color:_panel,borderRadius:BorderRadius.circular(16),child:ListTile(
            shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16)),
            leading:Icon(item.$2,color:brass),title:Text(item.$3),subtitle:Text(item.$4,style:_small),
            trailing:const Icon(Icons.chevron_right_rounded),
            onTap:_sending?null:()=>_switch(item.$1)))),
    ]);
  }

  Widget _quickEntry() => _column([
    Text(_searching?msgText('online_match_009'):msgText('online_match_010'),style:header),
    const SizedBox(height:14),
    if (_searching) ...[
      const LinearProgressIndicator(),
      const SizedBox(height:14),
      Text(msgText('online_match_011', [_seats]),style:_small),
      if (_withBots) Text(msgText('online_match_012'),style:_small),
    ] else ...[
      _choice(msgText('online_050'), msgText('online_051'), const [2,3,4,5,6],_seats,
        (n)=>_update((){_seats=n; if(_bots.length>=n)_bots.length=n-1;})),
      const SizedBox(height:16),
      ClaySwitchTile(contentPadding:EdgeInsets.zero,value:_withBots,
        onChanged:_sending?null:(v)=>_update(()=>_withBots=v),
        title:Text(msgText('online_match_013')),
        subtitle:Text(msgText('online_match_014'),style:_small)),
    ],
    const SizedBox(height:16),
    Text(msgText('online_match_015'),style:_small),
    const SizedBox(height:24),
    if (_formError != null) ...[
      Text(_formError!,style:const TextStyle(color:Color(0xffffb3ac))),
      if (_searching) TextButton(onPressed:_polling?null:_poll,child:Text(msgText('application_017'))),
      if (_searching && widget.player!.cancelPending)
        Text(msgText('online_match_016'),style:_small),
      if (_searching && !widget.player!.cancelPending)
        Text(msgText('online_match_017'),style:_small),
    ],
    if (_searching)
      OutlinedButton(onPressed:_cancelling?null:_cancelSearch,child:Text(_cancelling?msgText('online_match_018'):msgText('online_match_019')))
    else _button(msgText('online_match_020'), Icons.search, _sending?null:_startSearch),
  ]);

  List<Widget> _botChoices() => [
    const SizedBox(height:12),
    Row(children:[
      Expanded(child:Text(msgText('online_match_021', [_seats - _bots.length, _bots.length]),style:_small)),
      IconButton(tooltip:msgText('online_match_022'),onPressed:_sending||_bots.isEmpty?null:()=>_update(_bots.removeLast),
        icon:const Icon(Icons.remove_circle_outline)),
      IconButton(tooltip:msgText('online_match_023'),onPressed:_sending||_bots.length>=_seats-1?null:()=>_update(()=>_bots.add(-1)),
        icon:const Icon(Icons.add_circle_outline,color:brass)),
    ]),
    for(var i=0;i<_bots.length;i++) Row(children:[
      Expanded(child:Text(msgText('online_match_024', [i+1]),style:_small)),
      DropdownButton<int>(value:_bots[i],items:[
        DropdownMenuItem(value:-1,child:Text(msgText('online_match_025'))),
        for(final row in botLevels.indexed) DropdownMenuItem(value:row.$1,child:Text(row.$2)),
      ],onChanged:_sending?null:(v){if(v!=null)_update(()=>_bots[i]=v);}),
    ]),
  ];

  List<Widget> _shareControls()=>[
    _button(msgText('online_match_026'),Icons.ios_share_rounded,_sharing?null:()=>_share()),
    const SizedBox(height:8),
    Text(msgText('online_match_027'),style:_small,textAlign:TextAlign.center),
    TextButton(onPressed:_sharing?null:()=>_share(revoke:true),
      child:Text(_linkIssued?msgText('online_match_028'):msgText('online_match_029'))),
  ];

  VoidCallback? _playerAction(int seat) {
    final contacts = _contacts;
    if (_held || _sending || contacts == null || contacts.myId == null ||
        seat < 0 || seat == api.seat || seat >= _people.length) {
      return null;
    }
    final profile = _people[seat];
    if (profile == null || !validPublicId(profile.id)) return null;
    return () {
      if (!mounted || _held || !_foreground) return;
      unawaited(_showFriends(context,contacts,target:profile));
    };
  }

  Widget _seatLabel(int i, List names, int seats) {
    if (i>=seats-_levels.length) {
      final index = i-seats+_levels.length;
      final reserved = _lobby?['botNames'] as List?;
      final raw = i < names.length ? names[i] : reserved?[index];
      final title = localizedBotName(raw as String? ?? '', index+1);
      return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,style:const TextStyle(color:ivory,fontSize:16,fontWeight:FontWeight.w700)),
        Text(botLevels[_levels[index]],style:_small),
      ]);
    }
    if(i>=names.length) return Text(msgText('online_match_031'),style:_small);
    final p = i<_people.length ? _people[i] : null;
    final results = _levels.isNotEmpty ? p?.practice : _rated ? p?.ranked : p?.friendly;
    final category = _levels.isNotEmpty ? msgText('online_match_032') : _rated ? msgText('online_match_033') : msgText('online_match_034');
    final card = Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(names[i] as String,style:const TextStyle(color:ivory,fontSize:16,fontWeight:FontWeight.w700)),
      if (p!=null && results!=null) ...[
        Text('ID · ${p.id}',style:_small),
        Text(msgText('online_match_035', [category, results.points, results.wins, results.played]),style:_small),
      ],
    ]);
    final open = _playerAction(i);
    if (open == null || p == null) {
      return card;
    }
    return Material(color:Colors.transparent,child:InkWell(
      key: Key('friend-seat-$i'),
      borderRadius:BorderRadius.circular(14),
      onTap:open,
      child:Row(children:[
        Expanded(child:card),
        const SizedBox(width:4),
        Icon(Icons.person_add_alt_1_rounded,size:20,color:brass,
            semanticLabel:msgText('friendsActions',[p.nick])),
      ]),
    ));
  }

  void _showPlayers(Data state) {
    final names = state['names'] as List;
    showModalBottomSheet<void>(context:context,showDragHandle:true,useSafeArea:true,builder:(_)=>
      ListView(shrinkWrap:true,padding:const EdgeInsets.fromLTRB(20,0,20,24),children:[
        Text(_levels.isNotEmpty?msgText('online_match_032'):_rated?msgText('online_match_036'):msgText('online_match_037'),style:header),
        for(var i=0;i<names.length;i++) Padding(padding:const EdgeInsets.symmetric(vertical:10),
          child:_seatLabel(i,names,names.length)),
      ]));
  }
}
