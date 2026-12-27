// Browser-only implementation. One short synthetic alert, not music or a
// recording from another application. No network or audio package dependency.
// ignore_for_file: deprecated_member_use
import 'dart:html' as html;
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

html.AudioElement? _player;

String _tone(){
  const rate=16000,samples=2560;
  final bytes=ByteData(44+samples*2);
  void str(int offset,String value){
    for(var i=0;i<value.length;i++){bytes.setUint8(offset+i,value.codeUnitAt(i));}
  }
  str(0,'RIFF');bytes.setUint32(4,36+samples*2,Endian.little);str(8,'WAVE');
  str(12,'fmt ');bytes.setUint32(16,16,Endian.little);
  bytes.setUint16(20,1,Endian.little);bytes.setUint16(22,1,Endian.little);
  bytes.setUint32(24,rate,Endian.little);bytes.setUint32(28,rate*2,Endian.little);
  bytes.setUint16(32,2,Endian.little);bytes.setUint16(34,16,Endian.little);
  str(36,'data');bytes.setUint32(40,samples*2,Endian.little);
  for(var i=0;i<samples;i++){
    final t=i/rate,phase=i/samples;
    final envelope=math.min(1.0,phase*30)*math.pow(1-phase,2);
    final sample=math.sin(2*math.pi*740*t)*envelope*9500;
    bytes.setInt16(44+2*i,sample.round(),Endian.little);
  }
  return 'data:audio/wav;base64,${base64Encode(bytes.buffer.asUint8List())}';
}

Future<bool> playInboxAlert({bool preview=false})async{
  if(!preview&&html.document.hidden==true)return false;
  try{
    final player=_player??=(html.AudioElement()..src=_tone());
    player.currentTime=0;
    await player.play();
    return true;
  }catch(_){return false;} // Autoplay blocking is not a notification failure.
}
