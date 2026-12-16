
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import '../banco_dados.dart';
import '../playlist/auditor_bruto_playlist.dart';
import '../playlist/auditorias_page.dart';
import '../playlist/sincronizador_playlist.dart';
import 'home_page.dart';

class LoginPage extends StatefulWidget {
  final bool abrirParaAuditoria;

  const LoginPage({
    super.key,
    this.abrirParaAuditoria = false,
  });

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  static const Color fundo = Color(0xFF090914);
  static const Color painel = Color(0xFF151529);
  static const Color roxo = Color(0xFF793BFF);
  static const Color verde = Color(0xFF00E5A0);

  static const FlutterSecureStorage armazenamentoSeguro =
      FlutterSecureStorage();

  static const String chaveModo = 'mundo_play_modo';
  static const String chaveServidor = 'mundo_play_servidor';
  static const String chaveUsuario = 'mundo_play_usuario';
  static const String chaveSenha = 'mundo_play_senha';
  static const String chaveM3U = 'mundo_play_m3u';

  final BancoDados banco = BancoDados();

  final servidorController = TextEditingController();
  final usuarioController = TextEditingController();
  final senhaController = TextEditingController();
  final m3uController = TextEditingController();

  bool usarM3U = false;
  bool mostrarSenha = false;
  bool salvarDados = false;
  bool processando = true;
  bool inicializando = true;

  @override
  void initState() {
    super.initState();
    _inicializarAplicativo();
  }

  Future<void> _inicializarAplicativo() async {
    bool navegouParaHome = false;

    try {
      if (!widget.abrirParaAuditoria) {
        final catalogoId = await banco.obterCatalogoAtivoId(
          provedorId: 'padrao',
        );

        if (!mounted) return;

        if (catalogoId != null) {
          navegouParaHome = true;

          await Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => HomePage(
                catalogoId: catalogoId,
              ),
            ),
          );

          return;
        }
      }

      await _restaurarDadosAcesso();
    } catch (erro) {
      if (mounted) {
        mostrarMensagem(
          'Erro ao recuperar o catálogo: $erro',
        );
      }
    } finally {
      if (mounted && !navegouParaHome) {
        setState(() {
          processando = false;
          inicializando = false;
        });
      }
    }
  }

  Future<void> _restaurarDadosAcesso() async {
    try {
      final modo = await armazenamentoSeguro.read(
        key: chaveModo,
      );

      final servidor = await armazenamentoSeguro.read(
        key: chaveServidor,
      );

      final usuario = await armazenamentoSeguro.read(
        key: chaveUsuario,
      );

      final senha = await armazenamentoSeguro.read(
        key: chaveSenha,
      );

      final m3u = await armazenamentoSeguro.read(
        key: chaveM3U,
      );

      if (!mounted) return;

      setState(() {
        usarM3U = modo == 'm3u';

        servidorController.text = servidor ?? '';
        usuarioController.text = usuario ?? '';
        senhaController.text = senha ?? '';
        m3uController.text = m3u ?? '';

        salvarDados = modo != null;
      });
    } catch (erro) {
      if (mounted) {
        mostrarMensagem(
          'Não foi possível recuperar os dados salvos: $erro',
        );
      }
    }
  }

  Future<void> _persistirDadosAcesso() async {
    if (!salvarDados) {
      await _apagarDadosAcesso();
      return;
    }

    await armazenamentoSeguro.write(
      key: chaveModo,
      value: usarM3U ? 'm3u' : 'usuario',
    );

    await armazenamentoSeguro.write(
      key: chaveServidor,
      value: usarM3U ? '' : servidorController.text.trim(),
    );

    await armazenamentoSeguro.write(
      key: chaveUsuario,
      value: usarM3U ? '' : usuarioController.text.trim(),
    );

    await armazenamentoSeguro.write(
      key: chaveSenha,
      value: usarM3U ? '' : senhaController.text,
    );

    await armazenamentoSeguro.write(
      key: chaveM3U,
      value: usarM3U ? m3uController.text.trim() : '',
    );
  }

  Future<void> _apagarDadosAcesso() async {
    await armazenamentoSeguro.delete(key: chaveModo);
    await armazenamentoSeguro.delete(key: chaveServidor);
    await armazenamentoSeguro.delete(key: chaveUsuario);
    await armazenamentoSeguro.delete(key: chaveSenha);
    await armazenamentoSeguro.delete(key: chaveM3U);
  }

  bool _validarEnderecoM3U(String endereco) {
    final uri = Uri.tryParse(endereco);

    return uri != null &&
        uri.hasAuthority &&
        (uri.scheme == 'http' || uri.scheme == 'https');
  }

  Future<void> consultarAuditorias() async {
    if (processando) return;

    try {
      final documentos = await getApplicationDocumentsDirectory();

      if (!mounted) return;

      final diretorioAuditorias = Directory(
        '${documentos.path}${Platform.pathSeparator}auditorias',
      );

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AuditoriasPage(
            diretorioAuditorias: diretorioAuditorias,
          ),
        ),
      );
    } catch (erro) {
      if (mounted) {
        mostrarMensagem(
          'Não foi possível abrir as auditorias: $erro',
        );
      }
    }
  }

  Future<void> entrar() async {
    if (processando) return;

    if (usarM3U) {
      final endereco = m3uController.text.trim();

      if (endereco.isEmpty) {
        mostrarMensagem(
          'Informe o endereço da sua lista M3U.',
        );
        return;
      }

      if (!_validarEnderecoM3U(endereco)) {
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
      mostrarMensagem(
        'Preencha servidor, usuário e senha.',
      );
      return;
    }

    setState(() {
      processando = true;
    });

    try {
      await _persistirDadosAcesso();

      if (!mounted) return;

      mostrarMensagem(
        'Dados armazenados. A autenticação por usuário e senha ainda será integrada.',
      );
    } catch (erro) {
      if (mounted) {
        mostrarMensagem(
          'Não foi possível salvar os dados de acesso: $erro',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          processando = false;
        });
      }
    }
  }

  Future<void> auditarLista() async {
    if (processando) return;

    if (!usarM3U) {
      mostrarMensagem(
        'Selecione o modo LISTA M3U para realizar a auditoria.',
      );
      return;
    }

    final endereco = m3uController.text.trim();

    if (endereco.isEmpty) {
      mostrarMensagem(
        'Informe o endereço da lista M3U.',
      );
      return;
    }

    if (!_validarEnderecoM3U(endereco)) {
      mostrarMensagem(
        'Informe uma URL M3U válida, iniciando com http:// ou https://.',
      );
      return;
    }

    setState(() {
      processando = true;
    });

    final auditor = AuditorBrutoPlaylist();

    try {
      final documentos = await getApplicationDocumentsDirectory();

      final diretorioAuditorias = Directory(
        '${documentos.path}${Platform.pathSeparator}auditorias',
      );

      final resultado = await auditor.auditar(
        endereco: endereco,
        diretorio: diretorioAuditorias,
      );

      if (!mounted) return;

      mostrarMensagem(
        'Auditoria ${resultado.status}: '
        '${resultado.totalRegistros} registros. '
        'Relatórios salvos em ${resultado.diretorio}',
      );
    } catch (erro) {
      if (mounted) {
        mostrarMensagem(
          'Não foi possível executar a auditoria: $erro',
        );
      }
    } finally {
      auditor.dispose();

      if (mounted) {
        setState(() {
          processando = false;
        });
      }
    }
  }

  Future<void> importarM3U(String endereco) async {
    setState(() {
      processando = true;
    });

    final sincronizador = SincronizadorPlaylist();

    ImportacaoPlaylist? importacao;

    try {
      await _persistirDadosAcesso();

      importacao =
          await sincronizador.iniciarImportacaoProgressiva(
        endereco,
        provedorId: 'padrao',
      );

      if (!mounted) {
        unawaited(importacao.dispose());
        return;
      }

      final idCatalogo = importacao.catalogoId;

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
        'Não foi possível iniciar a importação: $erro',
      );

      setState(() {
        processando = false;
      });
    }
  }

  void mostrarMensagem(String mensagem) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(mensagem),
        duration: const Duration(seconds: 6),
      ),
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
          style: const TextStyle(
            color: Colors.white,
          ),
          decoration: InputDecoration(
            filled: true,
            fillColor: fundo,
            hintText: 'Digite $titulo',
            hintStyle: const TextStyle(
              color: Colors.white30,
            ),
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
      constraints: const BoxConstraints(
        maxWidth: 440,
      ),
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: painel,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: Colors.white12,
        ),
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
            style: TextStyle(
              color: Colors.white54,
              fontSize: 12,
            ),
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
              style: TextStyle(
                color: Colors.white70,
                fontSize: 13,
              ),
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
          if (usarM3U) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                onPressed: processando ? null : auditarLista,
                icon: const Icon(
                  Icons.fact_check_outlined,
                  color: verde,
                ),
                label: const Text(
                  'AUDITAR LISTA',
                  style: TextStyle(
                    color: verde,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: verde),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            height: 52,
            child: OutlinedButton.icon(
              onPressed: processando ? null : consultarAuditorias,
              icon: const Icon(
                Icons.folder_open_outlined,
                color: verde,
              ),
              label: const Text(
                'CONSULTAR AUDITORIAS',
                style: TextStyle(
                  color: verde,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1,
                ),
              ),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: verde),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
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
        padding: const EdgeInsets.symmetric(
          vertical: 13,
        ),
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
  void dispose() {
    servidorController.dispose();
    usuarioController.dispose();
    senhaController.dispose();
    m3uController.dispose();

    unawaited(banco.fechar());

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: fundo,
      body: SafeArea(
        child: Center(
          child: inicializando
              ? const CircularProgressIndicator(
                  color: verde,
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: painelLogin(),
                ),
        ),
      ),
    );
  }
}
