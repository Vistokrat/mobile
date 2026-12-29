import '../l10n/catalog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../deck.dart' show brass, ivory;
import 'config_store.dart';
import 'game_config.dart';

enum _Operation { copy, export, remove }

class ConfigLibrary extends StatefulWidget {
  const ConfigLibrary({super.key, required this.store, required this.current,
    required this.minimum});

  final ConfigStore store;
  final GameConfig Function() current;
  final int minimum;

  @override
  State<ConfigLibrary> createState() => _ConfigLibraryState();
}

class _ConfigLibraryState extends State<ConfigLibrary> {
  bool _ready = false, _busy = false;
  String? _error;
  ConfigStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      await store.read();
      if (!mounted) return;
      setState(() {
        _ready = true;
        _error = null;
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _ready = false;
        _error = msgText('config_library_001');
      });
    }
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _run(Future<void> Function() task) async {
    if (_busy || !_ready) return;
    setState(() => _busy = true);
    try {
      await task();
    } on FormatException {
      _notice(msgText('config_library_002'));
    } on PlatformException {
      _notice(msgText('config_library_003'));
    } on MissingPluginException {
      _notice(msgText('config_library_004'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String prompt, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true, title: Text(title), content: Text(prompt),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context),
              child: Text(msgText('application_046'))),
            FilledButton(onPressed: () => Navigator.pop(context, true),
              child: Text(action)),
          ],
        ),
      ) == true;

  Future<void> _commit(Future<bool> update, String message) async {
    final ok = await update;
    if (!mounted) return;
    if (!ok) {
      await _reload();
      _notice(msgText('config_library_005'));
    } else {
      _notice(message);
    }
  }

  Future<void> _save(GameConfig config, {String? copyOf}) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _ConfigName(
        initial: copyOf == null || copyOf.length > 35 ? '' : '$copyOf · 2',
        hint: config.title,
      ),
    );
    if (!mounted || name == null) return;
    if (name == copyOf) {
      _notice(msgText('config_library_006'));
      return;
    }
    final replace = store.items.containsKey(name);
    if (!replace && store.items.length >= maxConfigs) {
      _notice(msgText('config_library_007', [maxConfigs]));
      return;
    }
    if (replace && !await _confirm(msgText('config_library_008'),
        msgText('config_library_009', [name]),
        msgText('config_library_010'))) {
      return;
    }
    if (!mounted) return;
    await _commit(store.save(name, config, replace: replace), msgText('config_library_011', [name]));
  }

  Future<void> _preview(GameConfig config, {String? title}) async {
    if (config.humans < widget.minimum) {
      _notice(msgText('config_library_012'));
      return;
    }
    GameConfig? current;
    try {
      current = widget.current();
    } on FormatException {
      // Invalid drafts can be replaced. Show the complete setup in this case.
      current = null;
    }
    final accepted = await Navigator.push<bool>(context, MaterialPageRoute(
      builder: (_) => _Preview(config: config, current: current, name: title),
    ));
    if (accepted != true || !mounted) return;
    if (title == null) {
      await _save(config);
    } else {
      Navigator.pop(context, config);
    }
  }

  Future<void> _import() async {
    GameConfig? config;
    try {
      config = await store.importFile();
    } on FormatException {
      _notice(msgText('config_library_013', [store.mode.label]));
      return;
    }
    if (config != null && mounted) await _preview(config);
  }

  Future<void> _operation(_Operation op, String name) async {
    switch (op) {
      case _Operation.copy:
        await _save(store.items[name]!, copyOf: name);
      case _Operation.export:
        if (await store.exportFile(name)) _notice(msgText('config_library_014'));
      case _Operation.remove:
        if (await _confirm(msgText('config_library_015', [name]), msgText('config_library_016'),
            msgText('config_library_017')) && mounted) {
          await _commit(store.remove(name), msgText('config_library_018'));
        }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(msgText('config_library_019'))),
    body: SafeArea(
      child: !_ready ? Center(
        child: _error == null ? const CircularProgressIndicator() :
          Padding(padding: const EdgeInsets.all(24),child:Column(mainAxisSize: MainAxisSize.min,
            children: [Text(_error!),TextButton(onPressed: _reload, child: Text(msgText('application_017')))])),
      ) : ListView(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
        children: [
          Text(store.mode.label,style: const TextStyle(fontFamily:'Lora',fontSize:24,color:ivory)),
          const SizedBox(height:8),
          Text(msgText('config_library_020')),
          const SizedBox(height:18),
          FilledButton.icon(key: const Key('config-save'),
            onPressed: _busy ? null : () => _run(() async => _save(widget.current())),
            icon: const Icon(Icons.bookmark_add_outlined),
            label: Text(msgText('config_library_021'))),
          OutlinedButton.icon(key: const Key('config-import'),
            onPressed: _busy ? null : () => _run(_import),
            icon: const Icon(Icons.file_open_outlined),label: Text(msgText('config_library_022'))),
          const Divider(height:32),
          if (store.items.isEmpty)
            Text(msgText('config_library_023')),
          for (final item in store.items.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(item.key,style:const TextStyle(color:ivory,fontWeight:FontWeight.w700)),
              subtitle: Text(item.value.summary),
              onTap: _busy ? null : () => _run(() => _preview(item.value, title: item.key)),
              trailing: PopupMenuButton<_Operation>(
                enabled: !_busy,tooltip: msgText('config_library_024', [item.key]),
                onSelected: (op) => _run(() => _operation(op, item.key)),
                itemBuilder: (_) => [
                  PopupMenuItem(value:_Operation.copy,child: Text(msgText('config_library_025'))),
                  PopupMenuItem(value:_Operation.export,child: Text(msgText('config_library_026'))),
                  PopupMenuItem(value:_Operation.remove,child: Text(msgText('config_library_017'))),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

class _ConfigName extends StatefulWidget {
  const _ConfigName({required this.initial,required this.hint});
  final String initial, hint;
  @override
  State<_ConfigName> createState()=>_ConfigNameState();
}

class _ConfigNameState extends State<_ConfigName> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _error;
  void _submit(){
    final name = _controller.text.trim();
    if (!validConfigName(name)) {
      setState(() => _error = msgText('config_library_027'));
      return;
    }
    Navigator.pop(context, name);
  }
  @override
  void dispose(){
    _controller.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(
    scrollable:true,title: Text(msgText('config_library_028')),
    content: TextField(key:const Key('config-name'),controller:_controller,autofocus:true,
      maxLength:40, textInputAction:TextInputAction.done,onSubmitted:(_)=>_submit(),
      decoration: InputDecoration(hintText:widget.hint,errorText:_error,errorMaxLines:3)),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:Text(msgText('application_046'))),
      FilledButton(onPressed:_submit, child:Text(msgText('config_library_029'))),
    ],
  );
}

class _Preview extends StatelessWidget {
  const _Preview({required this.config,required this.current,required this.name});
  final String? name;
  final GameConfig config;
  final GameConfig? current;

  Map<String,String> _details(GameConfig value) {
    final rules=value.rules;
    return {
      msgText('config_library_030'):value.title,
      msgText('config_library_031'): '${value.humans}',
      msgText('config_library_032'):value.bots.isEmpty ? msgText('config_library_033'): value.bots.map((i)=>botLevels[i]).join(', '),
      msgText('config_library_034'):msgText('config_library_035', [value.dealer+1]),
      msgText('config_library_036'):value.club ? msgText('config_library_037'):'${rules['target']}',
      msgText('config_library_038'): value.timed ? msgText('config_library_039'):msgText('config_library_040'),
      msgText('config_library_041'): value.peek ? msgText('config_library_042'):msgText('config_library_043'),
      if(value.count==2) msgText('config_library_044'): value.noDummy ? msgText('config_library_045'):msgText('config_library_046'),
      if(value.profile=='peter') msgText('config_library_047'):rules['hard'] ? msgText('config_library_048'):msgText('config_library_033'),
      msgText('config_library_049'):rules['progress'].join(', '),
      msgText('config_library_050'):rules['starts'].join(', '),
      msgText('config_library_051'):rules['escape']==0 ? msgText('config_library_033'):msgText('config_library_052', [rules['escape']]),
      msgText('config_library_053'):switch(rules['zero']){
        'mountain'=>msgText('config_library_054'),'pool'=>msgText('config_library_055'),_=>msgText('config_library_056')},
      for(final entry in ruleOptions.entries)
        if(editableRule(entry.key, value.profile, value.mode))
          entry.value:rules[entry.key] ? msgText('config_library_048'):msgText('config_library_033'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final details = _details(config);
    final old = current==null ? <String,String>{} : _details(current!);
    final changed = details.keys.where((key)=>old[key]!=details[key]).toList();
    Widget row(String key, {bool change=false})=>Padding(
      padding:const EdgeInsets.symmetric(vertical:6),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(key,style:const TextStyle(color:Color(0xffb7d0c6))),
        Text(change && old[key]!=null ? '${old[key]} → ${details[key]}' : details[key]!,
          style:TextStyle(color:change ? brass:ivory,fontWeight: FontWeight.w600,fontSize:16)),
      ]));
    return Scaffold(
      appBar:AppBar(title: Text(name??msgText('config_library_057'))),
      body:SafeArea(child:ListView(padding:const EdgeInsets.fromLTRB(20,8,20,20),children:[
        Text(config.summary,style:const TextStyle(fontSize:19,color:ivory,fontWeight:FontWeight.bold)),
        const SizedBox(height:12),
        if(name==null)Text(msgText('config_library_058')),
        const SizedBox(height:12),
        if (changed.isEmpty) Text(msgText('config_library_059')),
        if (changed.isNotEmpty && current!=null)
          Text(msgText('config_library_060'),style:TextStyle(color:brass,fontSize:18,fontWeight:FontWeight.w700)),
        for (final key in changed) row(key,change:current!=null),
        if (changed.length < details.length)
          ExpansionTile(tilePadding:EdgeInsets.zero,title:Text(msgText('config_library_061')),
            children:[for(final key in details.keys) if(!changed.contains(key)) Align(alignment:Alignment.centerLeft,child:row(key))]),
      ])),
      bottomNavigationBar:SafeArea(top:false,child: Padding(
        padding:const EdgeInsets.fromLTRB(20,8,20,12),
        child:FilledButton(key:const Key('config-confirm'),
          onPressed:()=>Navigator.pop(context,true),
          child:Text(name==null ? msgText('config_library_062'):msgText('config_library_063'))))),
    );
  }
}
