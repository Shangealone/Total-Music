import 'package:flutter/material.dart';

/// Retains each page's widgets and raster cache between horizontal swipes.
class RetainedPage extends StatefulWidget {
  const RetainedPage({super.key, required this.child});
  final Widget child;

  @override
  State<RetainedPage> createState() => _RetainedPageState();
}

class _RetainedPageState extends State<RetainedPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RepaintBoundary(child: widget.child);
  }
}
