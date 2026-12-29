import 'l10n/catalog.dart';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'deck.dart';

// Local left-to-right order before rotating the edge into place.
List<int> sheetRecipients(int count,int writer) => [
  for(int step=1;step<count;step++)(writer+(count==3 ? step : -step))%count,
];

/// The three-player sheet faces the reader at the bottom. Four starts at left.
class PoolBoard extends StatelessWidget {
  const PoolBoard({super.key,required this.names,required this.pool,
    required this.mountain,required this.whists,required this.target,
    this.felt=false,this.viewer,this.showLabels=true});
  final List<String> names,pool,mountain;
  final List<List<String>> whists;
  final String target;
  final bool felt,showLabels;
  final int? viewer;

  // Switching off print never removes information from the accessible sheet.
  String _seat(int i) => [
    '${i+1} · ${names[i]}',
    msgText('scores_049', [mountain[i]]),
    msgText('scores_047', [pool[i]]),
    for(final j in sheetRecipients(names.length,i))
      msgText('scoreWhists', [names[j], whists[i][j]]),
  ].join('. ');

  @override
  Widget build(BuildContext context) => Center(child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth:430),
    child:AspectRatio(aspectRatio:1,child:DecoratedBox(
      decoration:BoxDecoration(
        borderRadius:BorderRadius.circular(15),
        gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
          colors:[Color(0xfffffcf0),Color(0xfffaf3df),Color(0xffede1c5)]),
        border:Border.all(color:const Color(0xffdecca7)),
        boxShadow:const [BoxShadow(color:Color(0x42001915),offset:Offset(0,4),blurRadius:9)]),
      child:Semantics(container:true,explicitChildNodes:true,
        label:target=='∞'?msgText('pool_board_001'):msgText('pool_board_002', [target]),
        child:CustomPaint(painter:_SheetPainter(this)))))));
}

class _SheetPainter extends CustomPainter {
  _SheetPainter(this.data);
  final PoolBoard data;
  static const inkColor=Color(0xff162f54);
  static const hill=Color(0xff8e3b2e);
  static const mutedInk=Color(0xff495e71);
  List<int> get _seats=>data.names.length==3?const [0,2,1]:const [0,1,2,3];
  int _seatAt(int position){
    final shift=data.viewer==null?0:data.viewer!-_seats[1];
    return (_seats[position]+shift)%_seats.length;
  }
  @override
  SemanticsBuilderCallback get semanticsBuilder=>(size){
    final third=size.width/3;
    final edges=[
      Rect.fromLTWH(0,0,third,size.height),
      Rect.fromLTWH(third,size.height-third,third,third),
      Rect.fromLTWH(size.width-third,0,third,size.height),
      Rect.fromLTWH(third,0,third,third),
    ];
    return [
      for(final position in _seats.asMap().keys)
        CustomPainterSemantics(rect:edges[position],properties:SemanticsProperties(
          label:data._seat(_seatAt(position)),textDirection:TextDirection.ltr)),
    ];
  };
  @override
  void paint(Canvas canvas, Size size){
    final n=data.names.length;
    final unit=size.width/320;
    canvas.save();
    canvas.scale(unit);
    final pen=line(const Color(0x99415874),1);
    for(double y=24;y<310;y+=20){
      canvas.drawLine(Offset(10,y),Offset(310,y),line(const Color(0x115277a8),.75));
    }
    const center=Offset(160,160);
    final labels=data.showLabels;
    // The lines rotate with each edge, but the ink stays upright. Scale a
    // long amount to its cell rather than ellipsizing a significant digit.
    void text(String label,double x,double y,double width,double font,
        {Color color=inkColor,double angle=0,bool name=false}){
      final p=TextPainter(text:TextSpan(text:label,style:TextStyle(
        fontFamily:'Manrope',fontSize:font,height:1,fontWeight:FontWeight.w800,color:color)),
        textDirection:TextDirection.ltr,maxLines:1,ellipsis:name?'…':null)
        ..layout(maxWidth:name?width:double.infinity);
      canvas.save();
      canvas.translate(x,y);
      canvas.rotate(-angle);
      if(p.width>width)canvas.scale(width/p.width);
      p.paint(canvas,Offset(-p.width/2,-p.height/2));
      canvas.restore();
      p.dispose();
    }
    for(int position=0;position<n;position++){
      final i=_seatAt(position);
      final angle=(1-position)*math.pi/2;
      canvas.save();
      canvas.translate(160,160);
      canvas.rotate(angle);
      final side=position.isEven;
      final isWall=n==3 && side;
      final leftWall=isWall && position==0;
      final direction=position<2?1.0:-1.0;
      if(i==data.viewer){
        canvas.drawPath(Path()..lineTo(-150,150)..lineTo(150,150)..close(),
          ink(const Color(0x16398470)));
      }
      if(!leftWall)canvas.drawLine(Offset.zero,const Offset(-150,150),pen);
      for(final y in [80.0,114.0]){
        canvas.drawLine(Offset(leftWall?-150:-y,y),Offset(isWall&&!leftWall?150:y,y),pen);
      }
      final left=leftWall?-150.0:-131.0;
      final right=isWall&&!leftWall?150.0:131.0;
      final recipients=sheetRecipients(n,i);
      for(int k=0;k<recipients.length;k++){
        final j=recipients[k];
        final span=(right-left)/recipients.length;
        final x=left+span*(k+.5);
        if(k!=0)canvas.drawLine(Offset(x-span/2,114),Offset(x-span/2,150),pen);
        final width=side?38.0:span-22;
        if(labels){
          text('→${j+1}',side?x-10*direction:x,side?131:131-10*direction,
            width,12,color:mutedInk,angle:angle);
        }
        final offset=labels?8*direction:0.0;
        text(data.whists[i][j],side?x+offset:x,side?131:131+offset,
          width,labels?17:19,angle:angle);
      }
      final caption=i==data.viewer?msgText('poolYou'):data.names[i];
      final name=labels?'${i+1} · $caption':'${i+1}';
      if(side){
        final row=isWall?-63*direction:0.0;
        final badge=isWall?-121*direction:-37*direction;
        text(name,badge,isWall?44:62,isWall?65:35,labels?14:17,angle:angle,
          color:green,name:true);
        if(labels){
          text(msgText('config_library_036'),row-11*direction,97,31,12,color:mutedInk,angle:angle);
          text(msgText('online_068'),row-11*direction,60,37,12,color:hill,angle:angle);
        }
        final y=row+(labels?9*direction:0);
        text(data.pool[i],y,97,31,18,angle:angle);
        text(data.mountain[i],y,60,36,18,color:hill,angle:angle);
      }else{
        text(name,0,40,65,labels?14:17,color:green,angle:angle,name:true);
        if(labels){
          text(msgText('online_068'),-27*direction,66,45,13,color:hill,angle:angle);
          text(msgText('config_library_036'),-32*direction,97,52,14,color:mutedInk,angle:angle);
        }
        text(data.mountain[i],labels?22*direction:0,66,labels?58:103,18,
          color:hill,angle:angle);
        text(data.pool[i],labels?26*direction:0,97,labels?70:135,20,angle:angle);
      }
      canvas.restore();
    }
    if(n==3)canvas.drawLine(center,const Offset(160,10),pen);
    canvas.drawCircle(center,27,ink(green));
    canvas.drawCircle(center,24.5,line(brass,1));
    if(labels && data.target!='∞'){
      text(msgText('pool_board_006'),160,151,35,10,color:brass);
      text(data.target,160,167,40,19,color:ivory);
    }else{
      text(data.target,160,160,41,20,color:ivory);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SheetPainter old)=>data!=old.data;
}
