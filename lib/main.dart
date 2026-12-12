
import 'package:flutter/material.dart';

import 'lib/responsivo/ambiente_aplicativo.dart';
import 'telas/login_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
