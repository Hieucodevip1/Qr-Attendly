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
  final VoidCallback? onOpen;
  const V2QiriSettingsPage({super.key,required this.enabled,required this.onChanged,this.onOpen});
  @override State<V2QiriSettingsPage> createState()=>_V2QiriSettingsPageState();
}
class _V2QiriSettingsPageState extends State<V2QiriSettingsPage>{
  late bool enabled=widget.enabled;
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(_t('Trợ lý QIRI','QIRI assistant'))),
    body:WorkspaceDetailList(maxWidth:620,children:[
      WorkspaceScopeHeader(icon:Icons.support_agent_rounded,title:'QIRI',
        scope:_t('Hỗ trợ học tập trong phạm vi tài khoản','Academic support within your account scope')),
      const SizedBox(height:14),
      V2Section(title:_t('Hiển thị','Display'),children:[
        SwitchListTile(key:const Key('qiri-enabled'),contentPadding:EdgeInsets.zero,
          title:Text(_t('Nút nổi QIRI','QIRI floating shortcut')),
          value:enabled,onChanged:(value){setState(()=>enabled=value);widget.onChanged(value);}),
      ]),
      V2Notice(message:_t('QIRI chỉ sử dụng nguồn dữ liệu được cấp quyền trong trường hoặc lớp đang chọn.','QIRI uses only authorized data for the selected school or class.')),
      if(widget.onOpen!=null)...[
        const SizedBox(height:12),
        FilledButton.icon(onPressed:widget.onOpen,icon:const Icon(Icons.chat_bubble_outline),label:Text(_t('Mở trợ lý','Open assistant'))),
      ],
    ]));
}

/// This code only identifies the current account. It is not a session token,
/// school credential, check-in QR or invitation. No server authorization is changed.
class V2IdentityCodePage extends StatelessWidget {
  final String uid;
  const V2IdentityCodePage({super.key,required this.uid});
  String get payload=>'qrattendly:user:$uid';
  @override Widget build(BuildContext context){
    final p=V2Design.of(context);
    return Scaffold(appBar:AppBar(title:Text(_t('QR cá nhân','Personal QR'))),
      body:WorkspaceDetailList(maxWidth:520,children:[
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
            SelectableText(uid,textAlign:TextAlign.center,style:TextStyle(color:p.accent,fontSize:16,fontWeight:FontWeight.w700)),
            const SizedBox(height:14),
            Wrap(spacing:8,runSpacing:8,alignment:WrapAlignment.center,children:[
              OutlinedButton.icon(key:const Key('v2-copy-uid'),onPressed:()=>_copy(context,uid),
                icon:const Icon(Icons.copy_outlined),label:Text(_t('Sao chép','Copy'))),
              OutlinedButton.icon(onPressed:()async{
                try{await Share.share(uid);}
                catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_t('Không thể chia sẻ trên thiết bị này','Sharing unavailable on this device'))));}
              },icon:const Icon(Icons.ios_share_outlined),label:Text(_t('Chia sẻ mã','Share ID'))),
            ]),
          ])),
          const SizedBox(height:12),
          V2Notice(tone:V2NoticeTone.warning,title:_t('Không dùng để điểm danh','Not an attendance QR'),
            message:_t('Đây là mã định danh tài khoản, không cấp quyền truy cập hoặc mời vào lớp. Chỉ chia sẻ khi cần.','This identifier gives no account access or class invitation. Share only when needed.')),
        ],
      ]));
  }
}
class V2AccountManagePage extends StatelessWidget{
  final String uid;
  final VoidCallback onProfile,onSecurity,onDeletion;
  final VoidCallback? onSignOut;
  const V2AccountManagePage({super.key,required this.uid,required this.onProfile,required this.onSecurity,
    required this.onDeletion,this.onSignOut});
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(_t('Quản lý tài khoản','Manage account'))),
    body:WorkspaceDetailList(maxWidth:620,children:[
      WorkspaceMenuGroup(title:_t('Thông tin','Information'),children:[
        WorkspaceMenuRow(icon:Icons.edit_outlined,title:_t('Chỉnh sửa thông tin','Edit information'),onTap:onProfile),
        WorkspaceMenuRow(icon:Icons.shield_outlined,title:_t('Bảo mật và mật khẩu','Security and password'),onTap:onSecurity),
        WorkspaceMenuRow(icon:Icons.qr_code_2,title:_t('Mã người dùng','Account ID'),onTap:()=>_open(context,V2IdentityCodePage(uid:uid))),
        if(uid.isNotEmpty)WorkspaceMenuRow(icon:Icons.copy_outlined,title:_t('Sao chép mã người dùng','Copy account ID'),onTap:()=>_copy(context,uid)),
      ]),
      const SizedBox(height:16),
      WorkspaceMenuGroup(title:_t('Tài khoản','Account'),children:[
        if(onSignOut!=null)WorkspaceMenuRow(icon:Icons.logout_rounded,title:'signOut'.tr,onTap:(){
          Navigator.of(context).pop(); // return to the actual dashboard first
          onSignOut!();
        }),
        WorkspaceMenuRow(icon:Icons.delete_outline,title:_t('Yêu cầu xóa tài khoản','Request account deletion'),onTap:onDeletion,destructive:true),
      ]),
    ]));
}
class V2SupportPage extends StatelessWidget{
  const V2SupportPage({super.key});
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(_t('Trợ giúp và hỗ trợ','Help and support'))),
    body:WorkspaceDetailList(maxWidth:620,children:[
      WorkspaceMenuGroup(title:_t('Hỗ trợ','Support'),children:[
        WorkspaceMenuRow(icon:Icons.menu_book_outlined,title:'onboardingTitle'.tr,
          onTap:()=>_open(context,const OnboardingHelpPage())),
        WorkspaceMenuRow(icon:Icons.mail_outline,title:'developerContactTitle'.tr,subtitle:AppContact.email,
          onTap:()=>_copy(context,AppContact.email)),
      ]),
      const SizedBox(height:16),
      WorkspaceMenuGroup(title:_t('Thông tin ứng dụng','App information'),children:[
        WorkspaceMenuRow(icon:Icons.privacy_tip_outlined,title:'privacyPolicy'.tr,onTap:()=>_open(context,const PrivacyPolicy())),
        WorkspaceMenuRow(icon:Icons.description_outlined,title:'termsConditions'.tr,onTap:()=>_open(context,const TermsCondition())),
        WorkspaceMenuRow(icon:Icons.info_outline,title:'about'.tr,onTap:()=>_open(context,const AboutAppPage())),
      ]),
    ]));
}
