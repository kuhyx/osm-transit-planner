import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens a page in the browser, or says that there is none: a phone can have
/// all its browsers removed or hidden.
Future<void> openPage(BuildContext context, Uri page) async {
  final s = S.of(context);
  try {
    if (await launchUrl(page, mode: LaunchMode.externalApplication)) return;
  } on PlatformException {
    // Android's way to say that no app took the link.
  }
  if (context.mounted) {
    showError(
      context,
      page.scheme == 'tel' ? s.noPhoneApp : s.noBrowser(page.host),
    );
  }
}
