import 'package:flutter/material.dart';

/// One breakpoint policy shared by account, school and management workspaces.
class WorkspaceLayout {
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
  const WorkspaceDetailList({super.key, required this.children});

  @override
  Widget build(BuildContext context) => SafeArea(
        child: LayoutBuilder(builder: (context, constraints) {
          final padding = constraints.maxWidth < 380 ? 12.0 : 20.0;
          final side = ((constraints.maxWidth - 1000) / 2)
              .clamp(padding, double.infinity).toDouble();
          return ListView(
            padding: EdgeInsets.fromLTRB(side, 16, side, 28),
            children: children,
          );
        }),
      );
}
