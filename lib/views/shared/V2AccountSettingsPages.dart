import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:qr_attendly/config/app_contact.dart';
import 'package:qr_attendly/config/v2_design.dart';
import 'package:qr_attendly/controllers/Shared/LocaleController.dart';
import 'package:qr_attendly/controllers/Shared/ThemeController.dart';
import 'package:qr_attendly/views/shared/About.dart';
import 'package:qr_attendly/views/shared/OnboardingGuide.dart';
import 'package:qr_attendly/views/shared/PrivacyPolicy.dart';
import 'package:qr_attendly/views/shared/TermsConidtion.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:qr_attendly/views/shared/WorkspaceComponents.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';
import 'package:qr_attendly/views/shared/V2ActionDialog.dart';
import 'package:qr_attendly/views/shared/V2HomeComponents.dart';

String _t(String vi,String en)=>Get.locale?.languageCode=='vi'?vi:en;

Future<void> _copy(BuildContext context,String value)async {
  await Clipboard.setData(ClipboardData(text:value));
  if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content:Text(_t('Đã sao chép','Copied'))));
}
void _open(BuildContext context,Widget page)=>Navigator.of(context).push<void>(
  MaterialPageRoute(builder:(_)=>page));

/// Real local preferences, not a second theme or language store.
class V2AppearancePage extends StatelessWidget {
  const V2AppearancePage({super.key});
  @override Widget build(BuildContext context) {
    final p=V2Design.of(context);
    return Scaffold(appBar:AppBar(title:Text(_t('Giao diện và ngôn ngữ','Appearance and language'))),
      body:WorkspaceDetailList(maxWidth:620,children:[
        if(Get.isRegistered<ThemeController>())Obx((){
          final c=Get.find<ThemeController>(),dark=c.isDarkMode.value;
          return V2Section(title:_t('Chế độ hiển thị','Display mode'),children:[
            Row(children:[
              for(final item in [(false,Icons.light_mode_outlined,_t('Sáng','Light')),(true,Icons.dark_mode_outlined,_t('Tối','Dark'))])...[
                if(item.$1)const SizedBox(width:8),
                Expanded(child:V2Panel(shadow:false,padding:const EdgeInsets.all(10),
                  onTap:dark==item.$1?null:c.toggleTheme,
                  child:Column(children:[
                    V2IconBox(icon:item.$2,size:42),
                    const SizedBox(height:8),
                    Text(item.$3,style:TextStyle(fontWeight:FontWeight.w700,color:p.ink)),
                    const SizedBox(height:4),
                    Icon(dark==item.$1?Icons.check_circle:Icons.radio_button_unchecked,
                      color:dark==item.$1?p.accent:p.muted,size:20),
                  ]))),
              ],
            ]),
          ]);
        }),
        if(Get.isRegistered<LocaleController>())Obx((){
          final controller=Get.find<LocaleController>();
          final locale=controller.currentLocale.value;
          return V2Section(title:_t('Ngôn ngữ','Language'),children:[
            V2Tabs(tabs:[
              V2Tab(key:const Key('appearance-vi'),label:'Tiếng Việt',
                selected:locale.languageCode=='vi',onTap:()=>controller.setLocale(LocaleController.vietnameseLocale)),
              V2Tab(key:const Key('appearance-en'),label:'English',
                selected:locale.languageCode=='en',onTap:()=>controller.setLocale(LocaleController.englishLocale)),
            ]),
          ]);
        }),
        V2Notice(message:_t('Cỡ chữ sử dụng thiết lập trợ năng của thiết bị.','Text size follows the device accessibility setting.')),
      ]));
  }
}
class V2QiriSettingsPage extends StatefulWidget {
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onOpen,onResetPosition,onClearHistory,onRefreshTerms;
  final Widget? bottomNavigationBar;
  final Map<String,String> terms;
  final String? selectedTerm;
  final ValueChanged<String>? onTermChanged;
  const V2QiriSettingsPage({super.key,required this.enabled,required this.onChanged,this.onOpen,
    this.onResetPosition,this.onClearHistory,this.onRefreshTerms,this.terms=const {},
    this.selectedTerm,this.onTermChanged,this.bottomNavigationBar});
  @override State<V2QiriSettingsPage> createState()=>_V2QiriSettingsPageState();
}
class _V2QiriSettingsPageState extends State<V2QiriSettingsPage>{
  late bool enabled=widget.enabled;
  late String? term=widget.selectedTerm;
  Future<void> _clear()async{
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(_t('Xóa lịch sử hội thoại?','Clear conversation history?')),
      content:Text(_t('Chỉ xóa nội dung hội thoại trong phiên này.','Only conversation content in this session is cleared.')),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(_t('Hủy','Cancel'))),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(_t('Xóa','Clear')))]));
    if(mounted&&confirmed==true){widget.onClearHistory?.call();ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content:Text(_t('Đã xóa lịch sử hội thoại','Conversation cleared'))));}
  }
  @override Widget build(BuildContext context){
    final p=V2Design.of(context);
    return Scaffold(backgroundColor:p.background,
      appBar:AppBar(backgroundColor:p.surface,title:Text(_t('Thiết lập QIRI','QIRI settings'))),
      bottomNavigationBar:widget.bottomNavigationBar,
      body:WorkspaceDetailList(maxWidth:620,children:[
        V2Panel(child:Column(children:[
          SwitchListTile(key:const Key('qiri-enabled'),contentPadding:EdgeInsets.zero,
            title:Text(_t('Hiển thị bong bóng QIRI','Show QIRI bubble'),style:const TextStyle(fontWeight:FontWeight.w700)),
            subtitle:Text(_t('Bật trên trang chủ','On the home screen')),value:enabled,
            onChanged:(v){setState(()=>enabled=v);widget.onChanged(v);}),
          Divider(color:p.line),
          ListTile(key:const Key('qiri-reset-position'),contentPadding:EdgeInsets.zero,
            leading:const V2IconBox(icon:Icons.refresh),title:Text(_t('Đặt lại vị trí bong bóng','Reset bubble position')),
            subtitle:Text(_t('Về góc trên phải','Return to top right')),trailing:const Icon(Icons.chevron_right),
            onTap:widget.onResetPosition==null?null:(){widget.onResetPosition!();ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content:Text(_t('Đã đặt lại vị trí','Position reset'))));}),
        ])),
        const SizedBox(height:12),
        V2Panel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(_t('Học kỳ mặc định','Default term'),style:const TextStyle(fontWeight:FontWeight.w700)),
          const SizedBox(height:8),
          DropdownButtonFormField<String>(key:const Key('qiri-default-term'),isExpanded:true,
            initialValue:widget.terms.containsKey(term)?term:null,
            hint:Text(_t('Chưa có học kỳ trong phạm vi','No available term')),
            items:widget.terms.entries.map((e)=>DropdownMenuItem(value:e.key,
              child:Text(e.value,overflow:TextOverflow.ellipsis))).toList(),
            onChanged:widget.terms.isEmpty||widget.onTermChanged==null?null:(v){
              if(v!=null){setState(()=>term=v);widget.onTermChanged!(v);}}),
          if(widget.onRefreshTerms!=null)TextButton(onPressed:(){Navigator.pop(context);widget.onRefreshTerms!();},
            child:Text(_t('Tải lại học kỳ','Reload terms'))),
          const SizedBox(height:12),
          ListTile(key:const Key('qiri-clear-conversation'),contentPadding:EdgeInsets.zero,
            leading:const V2IconBox(icon:Icons.history),
            title:Text(_t('Xóa lịch sử hội thoại','Clear conversation history')),
            subtitle:Text(_t('Chỉ xóa lịch sử phiên này','Only clears this session')),
            trailing:const Icon(Icons.chevron_right),onTap:widget.onClearHistory==null?null:_clear),
        ])),
        const SizedBox(height:12),
        V2Notice(title:_t('Dữ liệu chỉ đọc','Read-only data'),
          message:_t('QIRI trả lời trong phạm vi được cấp, không thay đổi kết quả học tập.','QIRI answers within authorized scope and does not modify academic records.')),
        if(widget.onOpen!=null)...[const SizedBox(height:12),
          OutlinedButton.icon(onPressed:widget.onOpen,icon:const Icon(Icons.chat_bubble_outline),label:Text(_t('Mở trợ lý','Open assistant')))],
      ]));
  }
}

/// This code only identifies the current account. It is not a session token,
/// school credential, check-in QR or invitation. No server authorization is changed.
class V2IdentityCodePage extends StatelessWidget {
  final String uid;
  final Widget? bottomNavigationBar;
  const V2IdentityCodePage({super.key,required this.uid,this.bottomNavigationBar});
  String get payload=>'qrattendly:user:$uid';
  @override Widget build(BuildContext context){
    final p=V2Design.of(context);
    return Scaffold(appBar:AppBar(title:Text(_t('QR cá nhân','Personal QR'))),bottomNavigationBar:bottomNavigationBar,
      body:WorkspaceDetailList(maxWidth:520,children:[
        Text(_t('QR cá nhân','Personal QR'),style:TextStyle(color:p.ink,fontSize:25,fontWeight:FontWeight.w800)),
        Text(_t('Mã định danh / kết nối tài khoản','Account identifier / connection'),style:TextStyle(color:p.muted)),
        const SizedBox(height:16),
        if(uid.isEmpty)V2DataState(icon:Icons.person_off_outlined,title:_t('Không có mã tài khoản','Account ID unavailable'))
        else ...[
          V2Panel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Center(child:LayoutBuilder(builder:(context,bounds){
              final size=bounds.maxWidth.clamp(0.0,232.0).toDouble();
              return Container(color:Colors.white,padding:const EdgeInsets.all(8),
                child:QrImageView(key:const Key('v2-personal-qr'),data:payload,size:(size-16).clamp(0.0,232.0).toDouble(),backgroundColor:Colors.white));
            })),
            const SizedBox(height:14),
            Text(_t('Mã định danh tài khoản','Account identifier'),textAlign:TextAlign.center,
              style:TextStyle(color:p.muted,fontSize:13)),
            const SizedBox(height:8),
            SelectableText(uid,textAlign:TextAlign.center,style:TextStyle(color:p.ink,fontSize:20,fontWeight:FontWeight.w800)),
            const SizedBox(height:14),
            Wrap(spacing:8,runSpacing:8,alignment:WrapAlignment.center,children:[
              OutlinedButton.icon(key:const Key('v2-copy-uid'),onPressed:()=>_copy(context,uid),
                icon:const Icon(Icons.copy_outlined),label:Text(_t('Sao chép','Copy'))),
              OutlinedButton.icon(onPressed:()async{
                try{await Share.share(uid);}
                catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_t('Không thể chia sẻ trên thiết bị này','Sharing unavailable on this device'))));}
              },icon:const Icon(Icons.ios_share_outlined),label:Text(_t('Chia sẻ','Share'))),
            ]),
          ])),
          const SizedBox(height:12),
          V2Notice(tone:V2NoticeTone.warning,title:_t('Không dùng để điểm danh','Not an attendance QR'),
            message:_t('Mã định danh khác mã điểm danh động. Lời mời vào lớp hiện dùng mã mời riêng; mã người dùng chưa cấp quyền tham gia lớp.','Personal identifiers are not dynamic attendance codes. Class invitations currently use separate invite codes; a user ID grants no class access.')),
        ],
      ]));
  }
}
Future<bool> confirmV2SignOut(BuildContext context)async{
  final answer=await showDialog<bool>(context:context,barrierColor:const Color(0x80081224),
    builder:(ctx)=>V2ActionDialog(title:_t('Đăng xuất?','Sign out?'),
      description:_t('Bạn sẽ trở về màn hình chọn tài khoản.','You will return to account selection.'),children:[
        OutlinedButton.icon(style:OutlinedButton.styleFrom(foregroundColor:V2Design.of(ctx).danger),
          onPressed:()=>Navigator.pop(ctx,true),icon:const Icon(Icons.logout),label:Text('signOut'.tr)),
        OutlinedButton(onPressed:()=>Navigator.pop(ctx,false),child:Text('cancel'.tr)),
      ]));
  return answer==true;
}
class V2AccountManagePage extends StatelessWidget{
  final String uid;
  final VoidCallback onProfile,onSecurity,onDeletion;
  final VoidCallback? onPassword,onSignOut;
  final Widget? bottomNavigationBar;
  const V2AccountManagePage({super.key,required this.uid,required this.onProfile,required this.onSecurity,
    required this.onDeletion,this.onPassword,this.onSignOut,this.bottomNavigationBar});
  Future<void> _deletion(BuildContext context)async{
    final review=await showDialog<bool>(context:context,barrierColor:const Color(0x80081224),
      builder:(ctx)=>V2ActionDialog(title:_t('Yêu cầu xóa tài khoản','Request account deletion'),
        description:_t('Cần xác minh danh tính, phân biệt tài khoản cá nhân và hồ sơ do trường quản lý. Chỉ xem quy trình, chưa xóa dữ liệu.','Identity verification and school record retention are required. Reviewing the process does not delete data.'),children:[
          FilledButton.icon(onPressed:()=>Navigator.pop(ctx,true),icon:const Icon(Icons.info_outline),label:Text(_t('Xem quy trình','View process'))),
          OutlinedButton(onPressed:()=>Navigator.pop(ctx,false),child:Text('cancel'.tr)),
        ]));
    if(context.mounted&&review==true)_open(context,V2SupportPage(onDeletion:onDeletion,bottomNavigationBar:bottomNavigationBar));
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(_t('Quản lý tài khoản','Manage account'))),bottomNavigationBar:bottomNavigationBar,
    body:WorkspaceDetailList(maxWidth:620,children:[
      Text(_t('Quản lý tài khoản','Manage account'),style:TextStyle(fontSize:25,fontWeight:FontWeight.w800,color:V2Design.of(context).ink)),
      const SizedBox(height:4),
      Text(_t('Quản lý thông tin và bảo mật tài khoản','Manage your information and account security')),
      const SizedBox(height:20),
      WorkspaceMenuGroup(title:_t('Thông tin','Information'),children:[
        WorkspaceMenuRow(icon:Icons.edit_outlined,title:_t('Chỉnh sửa thông tin','Edit information'),subtitle:_t('Hồ sơ và thông tin bổ sung','Profile and additional information'),onTap:onProfile),
        WorkspaceMenuRow(icon:Icons.lock_outline,title:_t('Đổi mật khẩu','Change password'),subtitle:_t('Bảo vệ tài khoản','Protect account'),onTap:onPassword??onSecurity),
        WorkspaceMenuRow(icon:Icons.qr_code_2,title:_t('Mã người dùng','Account ID'),subtitle:_t('QR cá nhân, sao chép mã','Personal QR, copy ID'),
          onTap:()=>_open(context,V2IdentityCodePage(uid:uid,bottomNavigationBar:bottomNavigationBar))),
      ]),
      const SizedBox(height:22),
      WorkspaceMenuGroup(title:_t('Tài khoản','Account'),children:[
        if(onSignOut!=null)WorkspaceMenuRow(icon:Icons.logout_rounded,title:'signOut'.tr,subtitle:_t('Kết thúc phiên đăng nhập','End sign-in session'),onTap:()async{
          if(await confirmV2SignOut(context)&&context.mounted){
            Navigator.of(context).pop();onSignOut!();
          }
        }),
        WorkspaceMenuRow(icon:Icons.warning_amber_rounded,title:_t('Yêu cầu xóa tài khoản','Request account deletion'),
          subtitle:_t('Xác minh và giữ dữ liệu học vụ theo quy định','Identity verification and school record retention'),onTap:()=>_deletion(context)),
      ]),
    ]));
}
class V2SupportPage extends StatefulWidget{
  const V2SupportPage({super.key,this.onDeletion,this.bottomNavigationBar});
  final VoidCallback? onDeletion;
  final Widget? bottomNavigationBar;
  @override State<V2SupportPage> createState()=>_V2SupportPageState();
}
class _V2SupportPageState extends State<V2SupportPage>{
  final _description=TextEditingController();
  String _type='ui';
  bool _busy=false;
  @override void dispose(){_description.dispose();super.dispose();}
  Future<void> _send()async{
    if(_description.text.trim().isEmpty||_busy)return;
    setState(()=>_busy=true);
    try{
      // Use an explicit share draft; no backend feedback endpoint exists.
      final types={'ui':_t('Giao diện','Interface'),'function':_t('Chức năng','Function'),'other':_t('Khác','Other')};
      await Share.share('QR Attendly · ${types[_type]}\n${AppContact.email}\n\n${_description.text.trim()}');
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_t('Không mở được chia sẻ. Hãy gửi tới ${AppContact.email}.','Sharing unavailable. Send to ${AppContact.email}.'))));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(_t('Trợ giúp & phản hồi','Help & feedback'))),bottomNavigationBar:widget.bottomNavigationBar,
    body:WorkspaceDetailList(maxWidth:620,children:[
      V2Panel(padding:EdgeInsets.zero,child:Column(children:[
        WorkspaceMenuRow(icon:Icons.help_outline,title:_t('Câu hỏi thường gặp','Frequently asked questions'),subtitle:_t('Hướng dẫn sử dụng','User guide'),
          onTap:()=>_open(context,const OnboardingHelpPage())),
        const Divider(height:1),
        WorkspaceMenuRow(icon:Icons.description_outlined,title:'termsConditions'.tr,
          subtitle:_t('Điều khoản sử dụng','Terms of use'),onTap:()=>_open(context,const TermsCondition())),
      ])),
      if(widget.onDeletion!=null)...[
        const SizedBox(height:14),
        V2Notice(title:_t('Quy trình xóa tài khoản','Account deletion process'),
          message:_t('Xác minh tài khoản, gửi yêu cầu và chờ kiểm tra. Hồ sơ học vụ do trường quản lý không bị xóa tự động.','Verify the account, submit a request, and await review. School-managed academic records are not automatically deleted.')),
        OutlinedButton(onPressed:widget.onDeletion,child:Text(_t('Xem trạng thái / gửi yêu cầu','View status / submit request'))),
      ],
      const SizedBox(height:22),
      V2HomeSectionTitle(title:_t('Báo cáo lỗi','Report an issue')),
      const SizedBox(height:10),Text(_t('Loại vấn đề','Issue type')),
      const SizedBox(height:7),
      DropdownButtonFormField<String>(value:_type,items:[
        DropdownMenuItem(value:'ui',child:Text(_t('Giao diện','Interface'))),
        DropdownMenuItem(value:'function',child:Text(_t('Chức năng','Function'))),
        DropdownMenuItem(value:'other',child:Text(_t('Khác','Other'))),
      ],onChanged:_busy?null:(v)=>setState(()=>_type=v??'ui')),
      const SizedBox(height:14),Text(_t('Mô tả','Description')),
      const SizedBox(height:7),
      TextField(controller:_description,maxLines:4,maxLength:1200,onChanged:(_)=>setState((){}),
        decoration:InputDecoration(hintText:_t('Kể lại các thao tác bạn gặp lỗi…','Describe the steps leading to the issue…'))),
      Text(_t('Mở bản chia sẻ để gửi tới ${AppContact.email}. Không nhập mật khẩu hoặc dữ liệu học vụ riêng tư.','Opens a share draft for ${AppContact.email}. Do not enter credentials or private academic data.')),
      const SizedBox(height:12),
      FilledButton.icon(onPressed:_busy||_description.text.trim().isEmpty?null:_send,icon:const Icon(Icons.send_outlined),
        label:Text(_t('Gửi phản hồi','Send feedback'))),
    ]));
}

class V2OtherSettingsPage extends StatelessWidget{
  const V2OtherSettingsPage({super.key,this.bottomNavigationBar});
  final Widget? bottomNavigationBar;
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(_t('Cài đặt khác','Other settings'))),bottomNavigationBar:bottomNavigationBar,
    body:WorkspaceDetailList(maxWidth:620,children:[
      WorkspaceMenuGroup(title:_t('Quyền riêng tư và phiên bản','Privacy and version'),children:[
        WorkspaceMenuRow(icon:Icons.privacy_tip_outlined,title:'privacyPolicy'.tr,onTap:()=>_open(context,const PrivacyPolicy())),
        WorkspaceMenuRow(icon:Icons.info_outline,title:'about'.tr,onTap:()=>_open(context,const AboutAppPage())),
        WorkspaceMenuRow(icon:Icons.mail_outline,title:'developerContactTitle'.tr,subtitle:AppContact.email,onTap:()=>_copy(context,AppContact.email)),
      ]),
    ]));
}
