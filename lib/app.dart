import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/app_identity.dart';
import 'core/theme/app_theme.dart';
import 'router/app_router.dart';
import 'shared/widgets/resume_refresh.dart';

class DeliveryApp extends ConsumerWidget {
  const DeliveryApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: AppIdentity.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      // Vietnamese for everything Material draws itself: date picker, dialog buttons, the text selection menu.
      locale: const Locale('vi'),
      supportedLocales: const [Locale('vi')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: router,
      builder: (context, child) => ResumeRefresh(child: child ?? const SizedBox.shrink()),
    );
  }
}
