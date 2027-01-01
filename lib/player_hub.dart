import 'l10n/strings.dart';
import 'app_updates.dart';
import 'package:material_ui/material_ui.dart';
import 'clay_plate.dart';
import 'deck.dart' show brass,ivory,choiceStyle;
import 'engine.dart';
import 'language_menu.dart';
import 'platform/online_store.dart' show installedRelease;
import 'player_stats.dart';
import 'setup.dart' show header, muted, botLevels;
import 'table_preferences.dart';
import 'table_audio.dart';

const _emptyBook=<String,dynamic>{'selected':'main','items':{'main':{'name':'Игрок 1'}}};
const _settings={'rules','names','humans','manual','dealer','timed','allow_peek','ai_v1'};

/// A preset is intentionally free of revision, game id, cards and clock balances.
Data freshTable(Data source)=>{for(final k in _settings)if(source.containsKey(k))k:source[k],'op':'new'};

class PlayerBook{
 const PlayerBook([this.book=_emptyBook,this.deviceLanguage='ru']);
 factory PlayerBook.onDevice(Data? saved,String language) {
   final code=supportedLanguage(language);
   if(saved!=null)return PlayerBook(saved,code);
   return PlayerBook(_emptyBook,code).update({
     'name':catalogs[code]!['player_hub_001'],'systemName':true,
   });
 }
 final Data book;
 final String deviceLanguage;
 String get language=>supportedLanguage(book['language']??deviceLanguage);
 String get owner=>book['selected'];
 Data get items=>book['items'];
 Data get current=>items[owner];
 String get name=>current['name'];
 Set<String> get solved=>(current['solved'] as List? ?? const []).whereType<String>().toSet();
 TablePreferences get preferences=>TablePreferences.fromJson(current['table']??const <String,dynamic>{});
 PlayerBook select(String id,{String? name})=>PlayerBook({...book,'selected':id,'items':<String,dynamic>{
   ...items,if(name!=null)id:<String,dynamic>{'name':name}}},deviceLanguage);
 PlayerBook update(Data patch)=>PlayerBook({...book,'items':<String,dynamic>{
   ...items, owner:<String,dynamic>{...current,...patch}}},deviceLanguage);
 PlayerBook withLanguage(String language){
   final code=supportedLanguage(language);
   final systemName=catalogs[code]!['player_hub_001']!;
   final main=items['main'] as Data?;
   final canTranslate=main?['systemName']==true && !items.entries.any((e)=>
       e.key!='main' && (e.value['name'] as String).toLowerCase()==systemName.toLowerCase());
   return PlayerBook({...book,'language':code,if(canTranslate)'items':<String,dynamic>{
     ...items,'main':<String,dynamic>{...main!,'name':systemName},
   }},deviceLanguage);
 }
}

class PlayerHub extends StatefulWidget {
 const PlayerHub({super.key,required this.initial,required this.engine,required this.save,this.onlineProfile,this.updates});
 final AppUpdates? updates;
 final VoidCallback? onlineProfile;
 final PlayerBook initial;
 final Engine engine;
 final Future<void> Function(PlayerBook) save;
 @override State<PlayerHub> createState()=>_PlayerHubState();
}
class _PlayerHubState extends State<PlayerHub>{
 final _release = installedRelease();
 late PlayerBook book=widget.initial;
 bool saving=false;
 String? error,languageError;
 Future<void> save(PlayerBook value)async{
   if(saving)return;
   setState((){saving=true;error=null;languageError=null;});
   try{
     await widget.save(value);
     book=value;
     if(mounted)appLanguage.value=value.language;
   }catch(e){
     final message=e is EngineFailure?e.message:msgText('player_hub_002');
     if(value.language!=book.language){
       languageError=message;
     }else{
       error=message;
     }
   }finally{if(mounted)setState(()=>saving=false);}
 }
 Future<void> add()async{
   String name='';
   final value=await showDialog<String>(context:context,builder:(ctx)=>StatefulBuilder(
     builder:(ctx,local){
       final duplicate=book.items.values.any((p)=>p['name'].toLowerCase()==name.toLowerCase());
       return AlertDialog(title:Text(msgText('player_hub_003')),content:TextField(
         autofocus:true,maxLength:24,textCapitalization:TextCapitalization.words,
         decoration:InputDecoration(labelText:msgText('player_hub_004'),errorText:duplicate?msgText('player_hub_005'):null),
         onChanged:(s)=>local(()=>name=s.trim())),
         actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(msgText('application_046'))),
         FilledButton(onPressed:duplicate||name.isEmpty?null:()=>Navigator.pop(ctx,name),child:Text(msgText('player_hub_006')))]);
     }));
   if(mounted && value!=null)await save(book.select(uniqueId(),name:value));
 }
 Future<void> settings()async{
   final prefs=await showTablePreferences(context,book.preferences);
   if(mounted && prefs!=null)await save(book.update({'table':prefs.toJson()}));
 }
 Widget preset(Data table,bool favorite){
   final labels=(table['ai_v1'] as List? ?? const []).map((level)=>botLevels[level]).join(' · ');
   return _Tile(icon:favorite?Icons.star_rounded:Icons.groups_2_outlined,
     label:favorite?msgText('player_hub_007'):msgText('player_hub_008'),
     detail:'${table["manual"]==true?msgText('player_hub_009'):""}${profiles[table["rules"]["profile"]]} · ${(table["names"] as List).join(", ")}${labels.isEmpty?"":"\n$labels"}',
     tap:()=>Navigator.pop(context,freshTable(table)));
 }
 @override Widget build(BuildContext context)=>PopScope(canPop:!saving,child:Scaffold(
   appBar:AppBar(title:Text(msgText('player_hub_010'),style:header),actions:[
     TextButton.icon(
       icon:Icon(book.preferences.sound.enabled?Icons.volume_up_outlined:Icons.volume_off_outlined),
       label:Text(msgText('application_070')),
       onPressed:saving?null:()async{
         final sound=await showSoundOptions(context,book.preferences.sound);
         if(mounted && sound!=null)await save(book.update({'table':book.preferences.copyWith(sound:sound).toJson()}));
       }),
   ]),
   body:SafeArea(child:AbsorbPointer(absorbing:saving,child:Center(child:ConstrainedBox(
     constraints:const BoxConstraints(maxWidth:560),
     child:ListView(key:ValueKey((book.owner,book.language)),
       padding:const EdgeInsets.fromLTRB(18,6,18,24),children:[
       if(saving)const LinearProgressIndicator(),
       if(error!=null)Text(error!,style:const TextStyle(color:Colors.amber)),
       ClayPlate(radius:24,child:Padding(padding:const EdgeInsets.fromLTRB(12,14,14,14),
         child:Row(children:[
           ProfileSeal(name:book.name),
           const SizedBox(width:12),
           Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
             Text.rich(TextSpan(children:[
               TextSpan(text:book.name,style:header.copyWith(fontSize:22)),
               TextSpan(text:msgText('player_hub_011'),style:TextStyle(
                 color:Color(0xffc7e0d5),fontSize:13,height:1.55)),
             ])),
             const SizedBox(height:7),
             Row(children:[
               const Icon(Icons.extension_rounded,size:16,color:brass),
               const SizedBox(width:6),
               Flexible(child:Text(msgText('player_hub_012', [book.solved.length]),
                 style:const TextStyle(color:ivory,fontWeight:FontWeight.w700,fontSize:13))),
             ]),
           ])),
         ]))),
       const SizedBox(height:16),
       LanguageMenu(value:book.language,
         onChanged:saving?null:(code)=>save(book.withLanguage(code))),
       if(languageError!=null)Semantics(liveRegion:true,
         child:Text(languageError!,style:const TextStyle(color:Colors.amber))),
       const SizedBox(height:14),
       Text(msgText('player_hub_013'),style:header),
       const SizedBox(height:6),
       Text(msgText('player_hub_014'),style:muted),
       const SizedBox(height:6),
       Wrap(spacing:8,runSpacing:4,children:[
        for(final e in book.items.entries)ChoiceChip(label:Text(e.value['name'],overflow:TextOverflow.ellipsis),
           labelStyle:choiceStyle(book.owner==e.key),
           selected:book.owner==e.key,onSelected:(v){if(v)save(book.select(e.key));}),
        if(book.items.length<32)ActionChip(avatar:const Icon(Icons.add,size:20),label:Text(msgText('player_hub_006')),onPressed:add)
       ]),
       const SizedBox(height:18),
       if(widget.onlineProfile!=null)
         _Tile(icon:Icons.public_rounded,label:msgText('online_profile_001'),detail:msgText('player_hub_015'),tap:widget.onlineProfile!),
       _Tile(icon:Icons.bar_chart_rounded,label:msgText('player_hub_016'),detail:msgText('player_hub_017'),
         tap:()=>Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>PlayerStats(
           engine:widget.engine,owner:book.owner,name:book.name)))),
       _Tile(icon:Icons.tune_rounded,label:msgText('application_069'),detail:msgText('player_hub_018'),tap:settings),
       const SizedBox(height:14),
       Text(msgText('player_hub_019'),style:header),
       if(book.current['favorite']!=null)preset(book.current['favorite'],true)
         else Padding(padding:EdgeInsets.only(top:10),child:Text(msgText('player_hub_020'),style:muted)),
       if(book.current['last']!=null)preset(book.current['last'],false),
       if(book.current['last']!=null||book.current['favorite']!=null)
         Text(msgText('player_hub_021'),style:muted),
       FutureBuilder<String?>(future:_release,builder:(context,state) {
         final version=state.data;
         if(version==null)return const SizedBox.shrink();
         return Padding(padding:const EdgeInsets.only(top:22),
           child:Text('Vistokrat $version',style:muted,textAlign:TextAlign.center));
       }),
       if (widget.updates?.supported == true)
         UpdateButton(updates:widget.updates!),
     ])))))));
}
class _Tile extends StatelessWidget{
 const _Tile({required this.icon,required this.label,required this.detail,required this.tap});
 final IconData icon;
 final String label,detail;
 final VoidCallback tap;
 @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.symmetric(vertical:6),
   child:ClayPlate(radius:18,child:ListTile(
    shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16)),contentPadding:const EdgeInsets.symmetric(horizontal:14,vertical:6),
    leading:ClayEmblem(icon),trailing:const Icon(Icons.chevron_right_rounded,color:brass),
    title:Text(label,style:const TextStyle(fontWeight:FontWeight.w700,color:ivory)),
    subtitle:Text(detail,style:muted),onTap:tap)));
}
