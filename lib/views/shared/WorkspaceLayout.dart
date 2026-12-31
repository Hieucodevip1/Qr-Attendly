import 'package:flutter/material.dart';
import 'package:qr_attendly/config/v2_design.dart';

/// One breakpoint policy shared by account, school and management workspaces.
class WorkspaceLayout {
  // Logical pixels, never the physical screenshot density or a forced text scale.
  // Short screens use less whitespace without shrinking system accessibility text.
  static bool compact(double width,double height)=>width<360||height<720;
  static bool compactOf(BuildContext context){
    final size=MediaQuery.sizeOf(context);
    return compact(size.width,size.height);
  }
  static double pageInset(double width)=>width<360?12:V2Design.pageInset;
  static int weekDayColumns(double width,double textScale)=>
    width>=326&&textScale<=1.3?7:4;
  static bool wideNavigation(double width,double textScale)=>width>=960&&textScale<=1.6;
  static int columns(double width,double textScale)=>width>=640&&textScale<=1.5?2:1;
  static double columnWidth(double width,int columns,{double gap=12})=>(width-gap*(columns-1))/columns;
}

/// Natural-height action cards: long Vietnamese/English labels and accessibility
/// font sizes wrap rather than getting clipped by a fixed grid aspect ratio.
class WorkspaceActionGrid extends StatelessWidget {
  final List<Widget> children;
  const WorkspaceActionGrid({super.key,required this.children});
  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(context,constraints){
    final count=WorkspaceLayout.columns(constraints.maxWidth,MediaQuery.textScalerOf(context).scale(1));
    final width=WorkspaceLayout.columnWidth(constraints.maxWidth,count);
    return Wrap(spacing:12,runSpacing:12,children:[
      for(final child in children)SizedBox(width:width,child:child),
    ]);
  });
}

/// A responsive page list for detailed profile and management screens.
class WorkspaceDetailList extends StatelessWidget {
  final List<Widget> children;
  final double maxWidth;
  const WorkspaceDetailList({super.key, required this.children,this.maxWidth=1000});

  @override
  Widget build(BuildContext context) => SafeArea(
        child: LayoutBuilder(builder: (context, constraints) {
          final padding = WorkspaceLayout.pageInset(constraints.maxWidth);
          final side = ((constraints.maxWidth - maxWidth) / 2)
              .clamp(padding, double.infinity).toDouble();
          return ListView(
            padding: EdgeInsets.fromLTRB(side, WorkspaceLayout.compactOf(context)?10:14, side, 24),
            children: children,
          );
        }),
      );
}
