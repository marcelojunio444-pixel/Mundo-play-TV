
import 'package:flutter/material.dart';

void main() {
  runApp(const MundoPlayApp());
}

const Color fundo = Color(0xFF080611);
const Color painel = Color(0xFF110D20);
const Color roxo = Color(0xFF8B35F5);
const Color verde = Color(0xFF20D45A);
const Color textoClaro = Color(0xFFF5F2FF);
const Color textoSuave = Color(0xFFB8B0CC);

class MundoPlayApp extends StatelessWidget {
  const MundoPlayApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mundo Play TV',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: fundo,
        colorScheme: ColorScheme.fromSeed(
          seedColor: verde,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const LoginPage(),
    );
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final formKey = GlobalKey<FormState>();

  final servidorController = TextEditingController();
  final usuarioController = TextEditingController();
  final senhaController = TextEditingController();
  final m3uController = TextEditingController();

  bool acessoM3u = false;
  bool mostrarSenha = false;
  bool salvarDados = true;

  @override
  void dispose() {
    servidorController.dispose();
    usuarioController.dispose();
    senhaController.dispose();
    m3uController.dispose();
    super.dispose();
  }

  void selecionarAcesso(bool m3u) {
    setState(() {
      acessoM3u = m3u;
    });
  }

  void entrar() {
    if (!formKey.currentState!.validate()) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Dados preenchidos. A integração com o provedor será implementada na próxima etapa.',
        ),
        duration: Duration(seconds: 4),
      ),
    );
  }

  String? validarCampo(String? valor) {
    if (valor == null || valor.trim().isEmpty) {
      return 'Preencha este campo';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment.topCenter,
            radius: 1.4,
            colors: [
              Color(0xFF21103D),
              fundo,
              Color(0xFF05040B),
            ],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 1100) {
                return construirTelaGrande();
              }

              return construirTelaPequena();
            },
          ),
        ),
      ),
    );
  }

  Widget construirTelaGrande() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(
        horizontal: 30,
        vertical: 24,
      ),
      child: Column(
        children: [
          construirLogo(),
          const SizedBox(height: 30),
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 3,
                child: construirPainelMac(),
              ),
              const SizedBox(width: 22),
              Expanded(
                flex: 6,
                child: construirPainelLogin(),
              ),
              const SizedBox(width: 22),
              Expanded(
                flex: 3,
                child: construirPainelQr(),
              ),
            ],
          ),
          const SizedBox(height: 25),
          construirRodape(),
        ],
      ),
    );
  }

  Widget construirTelaPequena() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          construirLogo(),
          const SizedBox(height: 28),
          construirPainelLogin(),
          const SizedBox(height: 18),
          construirPainelMac(),
          const SizedBox(height: 18),
          construirPainelQr(),
          const SizedBox(height: 25),
          construirRodape(),
        ],
      ),
    );
  }

  Widget construirLogo() {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: verde.withOpacity(0.12),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: verde.withOpacity(0.7),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: verde.withOpacity(0.22),
                    blurRadius: 20,
                  ),
                ],
              ),
              child: const Icon(
                Icons.play_arrow_rounded,
                color: verde,
                size: 42,
              ),
            ),
            const SizedBox(width: 14),
            const Flexible(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: 'MUNDO ',
                      style: TextStyle(color: Colors.white),
                    ),
                    TextSpan(
                      text: 'PLAY',
                      style: TextStyle(color: verde),
                    ),
                    TextSpan(
                      text: ' TV',
                      style: TextStyle(color: Colors.white),
                    ),
                  ],
                ),
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        const Text(
          'SEU ENTRETENIMENTO SEM LIMITES',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: textoSuave,
            fontSize: 12,
            letterSpacing: 2,
          ),
        ),
      ],
    );
  }

  Widget construirPainelMac() {
    return Container(
      constraints: const BoxConstraints(minHeight: 390),
      padding: const EdgeInsets.all(22),
      decoration: estiloPainel(),
      child: Column(
        children: [
          const Text(
            'CÓDIGO MAC',
            style: TextStyle(
              color: verde,
              fontSize: 19,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 25),
          const Text(
            'Identificação do dispositivo',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: textoClaro,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 22),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(
              color: Colors.black26,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: roxo.withOpacity(0.7),
              ),
            ),
            child: const Text(
              'Será disponibilizado',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: textoSuave,
                fontSize: 14,
              ),
            ),
          ),
          const SizedBox(height: 28),
          Container(
            height: 120,
            width: 170,
            decoration: BoxDecoration(
              border: Border.all(
                color: verde.withOpacity(0.7),
              ),
              borderRadius: BorderRadius.circular(12),
              color: verde.withOpacity(0.04),
            ),
            child: const Icon(
              Icons.desktop_windows_outlined,
              color: verde,
              size: 75,
            ),
          ),
          const SizedBox(height: 22),
          const Text(
            'Informe a identificação do seu dispositivo ao provedor para solicitar a liberação do acesso.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: textoSuave,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }

  Widget construirPainelLogin() {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: estiloPainel(),
      child: Form(
        key: formKey,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: botaoAcesso(
                    'ACESSO POR USUÁRIO',
                    !acessoM3u,
                    () => selecionarAcesso(false),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: botaoAcesso(
                    'ACESSO POR M3U',
                    acessoM3u,
                    () => selecionarAcesso(true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            if (!acessoM3u) ...[
              campo(
                controller: servidorController,
                titulo: 'ENDEREÇO DO SERVIDOR',
                dica: 'Ex.: http://servidor.com:8080',
                icone: Icons.dns_outlined,
                teclado: TextInputType.url,
              ),
              const SizedBox(height: 14),
              campo(
                controller: usuarioController,
                titulo: 'USUÁRIO',
                dica: 'Digite seu usuário',
                icone: Icons.person_outline,
              ),
              const SizedBox(height: 14),
              campo(
                controller: senhaController,
                titulo: 'SENHA',
                dica: 'Digite sua senha',
                icone: Icons.lock_outline,
                senha: true,
              ),
              const SizedBox(height: 14),
              campo(
                controller: m3uController,
                titulo: 'M3U / URL (OPCIONAL)',
                dica: 'Endereço da lista, se fornecido',
                icone: Icons.link,
                obrigatorio: false,
                teclado: TextInputType.url,
              ),
            ] else ...[
              campo(
                controller: m3uController,
                titulo: 'ENDEREÇO DA LISTA M3U',
                dica: 'Cole aqui o endereço da sua playlist',
                icone: Icons.link,
                teclado: TextInputType.url,
              ),
            ],

            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: verde,
                value: salvarDados,
                title: const Text(
                  'Salvar dados de acesso',
                  style: TextStyle(
                    color: textoClaro,
                    fontSize: 14,
                  ),
                ),
                onChanged: (valor) {
                  setState(() {
                    salvarDados = valor ?? false;
                  });
                },
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton(
                onPressed: entrar,
                style: ElevatedButton.styleFrom(
                  backgroundColor: verde,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 8,
                ),
                child: const Text(
                  'ENTRAR',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: OutlinedButton.icon(
                onPressed: () {
                  selecionarAcesso(true);
                },
                icon: const Icon(Icons.upload_file),
                label: const Text('CARREGAR PLAYLIST'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: verde,
                  side: const BorderSide(color: verde),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget botaoAcesso(
    String titulo,
    bool ativo,
    VoidCallback acao,
  ) {
    return InkWell(
      onTap: acao,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 15),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: ativo ? verde : Colors.white24,
              width: ativo ? 3 : 1,
            ),
          ),
        ),
        child: Text(
          titulo,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: ativo ? verde : textoSuave,
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget campo({
    required TextEditingController controller,
    required String titulo,
    required String dica,
    required IconData icone,
    bool senha = false,
    bool obrigatorio = true,
    TextInputType teclado = TextInputType.text,
  }) {
    return TextFormField(
      controller: controller,
      obscureText: senha && !mostrarSenha,
      keyboardType: teclado,
      style: const TextStyle(color: textoClaro),
      validator: obrigatorio ? validarCampo : null,
      decoration: InputDecoration(
        labelText: titulo,
        hintText: dica,
        labelStyle: const TextStyle(color: textoSuave),
        hintStyle: const TextStyle(
          color: Colors.white38,
          fontSize: 13,
        ),
        prefixIcon: Icon(icone, color: roxo),
        suffixIcon: senha
            ? IconButton(
                icon: Icon(
                  mostrarSenha
                      ? Icons.visibility
                      : Icons.visibility_off,
                  color: textoSuave,
                ),
                onPressed: () {
                  setState(() {
                    mostrarSenha = !mostrarSenha;
                  });
                },
              )
            : null,
        filled: true,
        fillColor: Colors.black.withOpacity(0.28),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(
            color: roxo.withOpacity(0.5),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(
            color: roxo.withOpacity(0.35),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(
            color: verde,
            width: 1.5,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: Colors.redAccent),
        ),
      ),
    );
  }

  Widget construirPainelQr() {
    return Container(
      constraints: const BoxConstraints(minHeight: 390),
      padding: const EdgeInsets.all(22),
      decoration: estiloPainel(),
      child: Column(
        children: [
          const Text(
            'QR CODE',
            style: TextStyle(
              color: verde,
              fontSize: 19,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            'Escaneie o QR Code para adicionar sua playlist ou vincular seu dispositivo.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: textoClaro,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 28),
          Container(
            width: 170,
            height: 170,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.06),
              border: Border.all(
                color: roxo,
                width: 2,
              ),
              borderRadius: BorderRadius.circular(15),
            ),
            child: const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.qr_code_2,
                  color: textoSuave,
                  size: 100,
                ),
                Text(
                  'QR CODE',
                  style: TextStyle(
                    color: textoSuave,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 25),
          const Text(
            'A leitura e a vinculação por QR Code serão ativadas na integração com o provedor.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: textoSuave,
              fontSize: 13,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget construirRodape() {
    return const Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.shield_outlined,
          color: verde,
          size: 19,
        ),
        SizedBox(width: 8),
        Flexible(
          child: Text(
            'Mundo Play TV • Protótipo em desenvolvimento',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: textoSuave,
              fontSize: 12,
            ),
          ),
        ),
      ],
    );
  }

  BoxDecoration estiloPainel() {
    return BoxDecoration(
      color: painel.withOpacity(0.88),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(
        color: roxo.withOpacity(0.48),
        width: 1.2,
      ),
      boxShadow: [
        BoxShadow(
          color: roxo.withOpacity(0.09),
          blurRadius: 22,
          spreadRadius: 1,
        ),
      ],
    );
  }
}
