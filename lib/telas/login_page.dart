
import 'dart:async';

import 'package:flutter/material.dart';

import '../playlist/sincronizador_playlist.dart';
import 'home_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  static const Color fundo = Color(0xFF090914);
  static const Color painel = Color(0xFF151529);
  static const Color roxo = Color(0xFF793BFF);
  static const Color verde = Color(0xFF00E5A0);

  final servidorController = TextEditingController();
  final usuarioController = TextEditingController();
  final senhaController = TextEditingController();
  final m3uController = TextEditingController();

  bool usarM3U = false;
  bool mostrarSenha = false;
  bool salvarDados = false;
  bool processando = false;

  @override
  void dispose() {
    servidorController.dispose();
    usuarioController.dispose();
    senhaController.dispose();
    m3uController.dispose();
    super.dispose();
  }

  Future<void> entrar() async {
    if (processando) return;

    if (usarM3U) {
      final endereco = m3uController.text.trim();

      if (endereco.isEmpty) {
        mostrarMensagem('Informe o endereço da sua lista M3U.');
        return;
      }

      final uri = Uri.tryParse(endereco);

      if (uri == null ||
          !uri.hasAuthority ||
          (uri.scheme != 'http' && uri.scheme != 'https')) {
        mostrarMensagem(
          'Informe uma URL M3U válida, iniciando com http:// ou https://.',
        );
        return;
      }

      await importarM3U(endereco);
      return;
    }

    if (servidorController.text.trim().isEmpty ||
        usuarioController.text.trim().isEmpty ||
        senhaController.text.isEmpty) {
      mostrarMensagem('Preencha servidor, usuário e senha.');
      return;
    }

    mostrarMensagem(
      'A autenticação por usuário e senha será integrada em outra etapa.',
    );
  }

  Future<void> importarM3U(String endereco) async {
    setState(() {
      processando = true;
    });

    final sincronizador = SincronizadorPlaylist();

    ImportacaoPlaylist? importacao;

    try {
      // Aguarda somente o primeiro lote ser gravado.
      // A importação completa continua em segundo plano.
      importacao =
          await sincronizador.iniciarImportacaoProgressiva(
        endereco,
        provedorId: 'padrao',
      );

      if (!mounted) {
        // A Home não poderá assumir a importação.
        // O dispose aguarda a conclusão antes de fechar os recursos.
        unawaited(importacao.dispose());
        return;
      }

      final idCatalogo = importacao.catalogoId;

      // A partir daqui, a Home assume a responsabilidade
      // de acompanhar e liberar a importação.
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => HomePage(
            catalogoId: idCatalogo,
            importacao: importacao!,
          ),
        ),
      );
    } catch (erro) {
      if (importacao != null) {
        unawaited(importacao.dispose());
      } else {
        await sincronizador.dispose();
      }

      if (!mounted) return;

      mostrarMensagem(
        'Não foi possível iniciar a importação: ${erro.toString()}',
      );

      setState(() {
        processando = false;
      });
    }
  }

  void mostrarMensagem(String mensagem) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensagem)),
    );
  }

  Widget campo({
    required String titulo,
    required TextEditingController controller,
    bool senha = false,
    TextInputType teclado = TextInputType.text,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          obscureText: senha && !mostrarSenha,
          keyboardType: teclado,
          enabled: !processando,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            filled: true,
            fillColor: fundo,
            hintText: 'Digite $titulo',
            hintStyle: const TextStyle(color: Colors.white30),
            suffixIcon: senha
                ? IconButton(
                    icon: Icon(
                      mostrarSenha
                          ? Icons.visibility_off
                          : Icons.visibility,
                      color: Colors.white54,
                    ),
                    onPressed: () {
                      setState(() {
                        mostrarSenha = !mostrarSenha;
                      });
                    },
                  )
                : null,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ],
    );
  }

  Widget painelLogin() {
    return Container(
      constraints: const BoxConstraints(maxWidth: 440),
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: painel,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white12),
        boxShadow: [
          BoxShadow(
            color: roxo.withValues(alpha: 0.12),
            blurRadius: 30,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.play_circle_fill,
            color: verde,
            size: 58,
          ),
          const SizedBox(height: 10),
          const Text(
            'MUNDO PLAY TV',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 23,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Entre com os dados fornecidos pelo seu provedor',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white54, fontSize: 12),
          ),
          const SizedBox(height: 28),
          Row(
            children: [
              Expanded(
                child: escolhaAcesso(
                  'USUÁRIO',
                  !usarM3U,
                  () => setState(() => usarM3U = false),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: escolhaAcesso(
                  'LISTA M3U',
                  usarM3U,
                  () => setState(() => usarM3U = true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          if (!usarM3U) ...[
            campo(
              titulo: 'servidor',
              controller: servidorController,
              teclado: TextInputType.url,
            ),
            const SizedBox(height: 16),
            campo(
              titulo: 'usuário',
              controller: usuarioController,
            ),
            const SizedBox(height: 16),
            campo(
              titulo: 'senha',
              controller: senhaController,
              senha: true,
            ),
          ] else ...[
            campo(
              titulo: 'URL da lista M3U',
              controller: m3uController,
              teclado: TextInputType.url,
            ),
          ],
          const SizedBox(height: 16),
          CheckboxListTile(
            value: salvarDados,
            onChanged: processando
                ? null
                : (valor) {
                    setState(() {
                      salvarDados = valor ?? false;
                    });
                  },
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            activeColor: verde,
            title: const Text(
              'Salvar dados de acesso',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 52,
            child: ElevatedButton(
              onPressed: processando ? null : entrar,
              style: ElevatedButton.styleFrom(
                backgroundColor: roxo,
                foregroundColor: Colors.white,
                disabledBackgroundColor: roxo.withValues(alpha: 0.5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: processando
                  ? const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        ),
                        SizedBox(width: 12),
                        Text('PREPARANDO CATÁLOGO...'),
                      ],
                    )
                  : const Text(
                      'ENTRAR',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'Não fornecemos listas ou credenciais. Utilize os dados do seu provedor.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white38,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget escolhaAcesso(
    String titulo,
    bool selecionado,
    VoidCallback aoTocar,
  ) {
    return GestureDetector(
      onTap: processando ? null : aoTocar,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          color: selecionado
              ? roxo.withValues(alpha: 0.25)
              : fundo,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selecionado ? roxo : Colors.white12,
          ),
        ),
        child: Text(
          titulo,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: selecionado ? verde : Colors.white60,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: fundo,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: painelLogin(),
          ),
        ),
      ),
    );
  }
}
