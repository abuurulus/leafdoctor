import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'core/app_state.dart';
import 'ui/crop_picker_page.dart';
import 'ui/home_page.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final state = AppState();
  runApp(AppScope(state: state, child: const LeafDoctorApp()));
  state.init();
}

/// The one piece of shared state, without a state-management package.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

class LeafDoctorApp extends StatelessWidget {
  const LeafDoctorApp({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return MaterialApp(
      title: s.lang == 'bn' ? 'পাতা ডাক্তার' : 'Leaf Doctor',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      locale: Locale(s.lang),
      supportedLocales: const [Locale('bn'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: !s.ready
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : s.myCrops.isEmpty
              ? const CropPickerPage(firstRun: true)
              : const MainShell(),
    );
  }
}
