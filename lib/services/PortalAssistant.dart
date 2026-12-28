/// Deterministic, read-only intents. Administrative operations are deliberately
/// not supported: ambiguous text never becomes an API mutation.
enum PortalIntent { schools, activity, operations, attendance, absences, risks, lessonChanges, unsupported }

String _fold(String value){
  const accents=['àáảãạăằắẳẵặâầấẩẫậ','èéẻẽẹêềếểễệ','ìíỉĩị','òóỏõọôồốổỗộơờớởỡợ','ùúủũụưừứửữự','ỳýỷỹỵ','đ'];
  const replacements=['a','e','i','o','u','y','d'];
  var text=value.toLowerCase().trim();
  for(var i=0;i<accents.length;i++){text=text.replaceAll(RegExp('[${accents[i]}]'),replacements[i]);}
  return text.replaceAll(RegExp(r'\s+'),' ');
}
PortalIntent portalIntent(String question,{required bool platform}){
  final q=_fold(question);
  if(q.isEmpty||q.length>300||RegExp(r'\b(xoa|sua|doi|cap nhat|khoa|mo khoa|gui|phe duyet|delete|update|change|revoke|send|approve|password)\b').hasMatch(q))return PortalIntent.unsupported;
  bool any(List<String> patterns)=>patterns.any(q.contains);
  if(platform){
    if(any(['service','dich vu','loi','nghen','health','worker','dong bo','operation']))return PortalIntent.operations;
    if(any(['truong','school']))return PortalIntent.schools;
    if(any(['qr','hoat dong','activity','lesson','buoi hoc','diem danh']))return PortalIntent.activity;
  }else{
    if(any(['nguy co','canh bao','risk','threshold','nguong']))return PortalIntent.risks;
    if(any(['hoc bu','huy','nghi hoc','makeup','cancel']))return PortalIntent.lessonChanges;
    if(any(['vang','absen']))return PortalIntent.absences;
    if(any(['chuyen can','diem danh','attendance','ti le','ty le']))return PortalIntent.attendance;
  }
  return PortalIntent.unsupported;
}
