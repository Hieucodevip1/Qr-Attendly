import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const timetableDocumentMaxBytes=8*1024*1024;
const timetableDocumentMaxPages=8;
const timetableDocumentTypes=['pdf','jpg','jpeg','png'];
const _invalidDocument=FormatException('Invalid or unsupported timetable document.');

bool get timetableDocumentAvailable=>!kIsWeb&&defaultTargetPlatform==TargetPlatform.android;

class _OcrLine {
  final String text;
  final int left,top,right,bottom;
  const _OcrLine(this.text,this.left,this.top,this.right,this.bottom);
  double get center=>(top+bottom)/2;
  int get height=>bottom-top;
  factory _OcrLine.fromNative(Object? value){
    if(value is! Map)throw _invalidDocument;
    final text=value['text'],l=value['left'],t=value['top'],r=value['right'],b=value['bottom'];
    if(text is! String||text.trim().isEmpty||text.length>2000||
      l is! int||t is! int||r is! int||b is! int||r<=l||b<=t||
      [l,t,r,b].any((v)=>v.abs()>10000))throw _invalidDocument;
    return _OcrLine(text.trim(),l,t,r,b);
  }
}

/// OCR engines often return text blocks column-by-column. Reassemble
/// approximate horizontal rows for a reviewable table; never infer cells.
String reviewableDocumentText(Object? pages){
  if(pages is! List||pages.isEmpty||pages.length>timetableDocumentMaxPages)throw _invalidDocument;
  final output=<String>[];
  var totalLines=0;
  for(final page in pages){
    if(page is! List||page.isEmpty||page.length>1200)throw _invalidDocument;
    totalLines+=page.length;
    if(totalLines>3000)throw _invalidDocument;
    final lines=page.map(_OcrLine.fromNative).toList()
      ..sort((a,b)=>a.center.compareTo(b.center));
    final rows=<List<_OcrLine>>[];
    for(final line in lines){
      if(rows.isEmpty){rows.add([line]);continue;}
      final anchor=rows.last.first;
      final overlap=math.min(line.bottom,anchor.bottom)-math.max(line.top,anchor.top);
      if(overlap>=math.min(line.height,anchor.height)*.55&&
        (line.center-anchor.center).abs()<=math.max(line.height,anchor.height)*.45){
        rows.last.add(line);
      }else{rows.add([line]);}
    }
    for(final row in rows){
      row.sort((a,b)=>a.left.compareTo(b.left));
      output.add(row.map((l)=>l.text.replaceAll(RegExp(r'[\r\n\t]+'),' ')).join('\t'));
    }
    output.add('');
  }
  final text=output.join('\n').trim();
  if(text.isEmpty||utf8.encode(text).length>128*1024)throw _invalidDocument;
  return text;
}

Future<String> recognizeTimetableDocument(Uint8List bytes,String type)async{
  if(!timetableDocumentAvailable||bytes.isEmpty||bytes.length>timetableDocumentMaxBytes||
    !timetableDocumentTypes.contains(type))throw _invalidDocument;
  final result=await const MethodChannel('qr_attendly/timetable_document')
      .invokeMethod<Object?>('recognize',{'bytes':bytes,'type':type});
  return reviewableDocumentText(result);
}
