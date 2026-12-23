import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import 'analysis_workspace.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return M3EMaterialApp(
      title: 'R2Gui',
      debugShowCheckedModeBanner: false,
      data: M3EThemeData.light(seedColor: const Color(0xff6551a1)),
      autoTheming: true,
      home: const AnalysisWorkspace(),
    );
  }
}
