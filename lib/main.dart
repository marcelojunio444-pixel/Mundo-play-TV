import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart';

import 'lib/responsivo/ambiente_aplicativo.dart';
import 'telas/login_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // O Mundo Play TV usa uma interface horizontal em celulares e TVs.
  // A orientação é definida antes da primeira tela para evitar salto de layout.
  // Permite as duas orientações de paisagem para respeitar a rotação física.
  if (defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS) {
    await SystemChrome.setPreferredOrientations(
      const <DeviceOrientation>[
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ],
    );
  }

  runApp(const MundoPlayTV());
}

class MundoPlayTV extends StatelessWidget {
  const MundoPlayTV({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mundo Play TV',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF090914),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF793BFF),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      builder: (context, child) {
        return NucleoResponsivo(
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const LoginPage(),
    );
  }
}
