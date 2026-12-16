
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

class AuditoriasPage extends StatefulWidget {
  final Directory diretorioAuditorias;

  const AuditoriasPage({
    super.key,
    required this.diretorioAuditorias,
  });

  @override
  State<AuditoriasPage> createState() => _AuditoriasPageState();
}

class _AuditoriasPageState extends State<AuditoriasPage> {
  static const Color fundo = Color(0xFF090914);
  static const Color painel = Color(0xFF151529);
  static const Color verde = Color(0xFF00E5A0);

  bool carregando = true;
  String? erro;
  List<AuditoriaEncontrada> auditorias = [];

  @override
  void initState() {
    super.initState();
    carregarAuditorias();
  }

  Future<void> carregarAuditorias() async {
    setState(() {
      carregando = true;
      erro = null;
    });

    try {
      final raiz = widget.diretorioAuditorias;

      if (!await raiz.exists()) {
        auditorias = [];
      } else {
        final diretorios = await raiz.list().toList();
        final encontradas = <AuditoriaEncontrada>[];

        for (final item in diretorios) {
          if (item is! Directory) continue;

          final resumo = File(
            '${item.path}${Platform.pathSeparator}resumo.json',
          );

          final registros = File(
            '${item.path}${Platform.pathSeparator}registros.jsonl',
          );

          if (!await resumo.exists()) continue;

          try {
            final conteudo = await resumo.readAsString();
            final dados = jsonDecode(conteudo);

            if (dados is! Map<String, dynamic>) continue;

            encontradas.add(
              AuditoriaEncontrada(
                diretorio: item,
                arquivoResumo: resumo,
                arquivoRegistros: registros,
                dados: dados,
              ),
            );
          } catch (_) {
            // Um resumo corrompido não impede a leitura dos demais.
          }
        }

        encontradas.sort(
          (a, b) => b.diretorio.path.compareTo(a.diretorio.path),
        );

        auditorias = encontradas;
      }
    } catch (e) {
      erro = 'Não foi possível localizar as auditorias: $e';
    }

    if (!mounted) return;

    setState(() {
      carregando = false;
    });
  }

  String valor(dynamic valor) {
    if (valor == null) return 'Não informado';
    return valor.toString();
  }

  String formatarData(dynamic valor) {
    if (valor == null) return 'Data não informada';

    final data = DateTime.tryParse(valor.toString());

    if (data == null) return valor.toString();

    final local = data.toLocal();

    String dois(int n) => n.toString().padLeft(2, '0');

    return '${dois(local.day)}/${dois(local.month)}/${local.year} '
        '${dois(local.hour)}:${dois(local.minute)}';
  }

  Color corStatus(String status) {
    if (status == 'concluida') return verde;
    if (status == 'concluida_sem_registros') return Colors.orange;
    if (status == 'interrompida') return Colors.redAccent;
    return Colors.white70;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: fundo,
      appBar: AppBar(
        backgroundColor: painel,
        foregroundColor: Colors.white,
        title: const Text('AUDITORIAS DA PLAYLIST'),
        actions: [
          IconButton(
            onPressed: carregando ? null : carregarAuditorias,
            icon: const Icon(Icons.refresh),
            tooltip: 'Atualizar',
          ),
        ],
      ),
      body: carregando
          ? const Center(
              child: CircularProgressIndicator(color: verde),
            )
          : erro != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      erro!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
                )
              : auditorias.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Nenhuma auditoria com resumo.json foi encontrada.\n\n'
                          'Os arquivos podem não ter sido criados ou '
                          'podem estar em outro diretório.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white70,
                            height: 1.5,
                          ),
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: carregarAuditorias,
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: auditorias.length,
                        itemBuilder: (context, index) {
                          final auditoria = auditorias[index];
                          final dados = auditoria.dados;
                          final status = valor(dados['status']);

                          return Card(
                            color: painel,
                            margin: const EdgeInsets.only(bottom: 12),
                            child: ListTile(
                              contentPadding: const EdgeInsets.all(16),
                              title: Text(
                                formatarData(dados['inicio_utc']),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Status: $status',
                                      style: TextStyle(
                                        color: corStatus(status),
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      'Registros: ${valor(dados['total_registros'])}',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                      ),
                                    ),
                                    Text(
                                      'Inválidos: ${valor(dados['registros_invalidos'])}',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              trailing: const Icon(
                                Icons.arrow_forward_ios,
                                color: verde,
                              ),
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => DetalhesAuditoriaPage(
                                      auditoria: auditoria,
                                    ),
                                  ),
                                );
                              },
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}

class AuditoriaEncontrada {
  final Directory diretorio;
  final File arquivoResumo;
  final File arquivoRegistros;
  final Map<String, dynamic> dados;

  const AuditoriaEncontrada({
    required this.diretorio,
    required this.arquivoResumo,
    required this.arquivoRegistros,
    required this.dados,
  });
}

class DetalhesAuditoriaPage extends StatefulWidget {
  final AuditoriaEncontrada auditoria;

  const DetalhesAuditoriaPage({
    super.key,
    required this.auditoria,
  });

  @override
  State<DetalhesAuditoriaPage> createState() =>
      _DetalhesAuditoriaPageState();
}

class _DetalhesAuditoriaPageState extends State<DetalhesAuditoriaPage> {
  static const Color fundo = Color(0xFF090914);
  static const Color painel = Color(0xFF151529);
  static const Color verde = Color(0xFF00E5A0);

  final TextEditingController pesquisaController = TextEditingController();

  List<Map<String, dynamic>> registros = [];
  bool carregandoRegistros = false;
  bool registrosCarregados = false;
  String? erroRegistros;
  String filtro = '';

  Map<String, dynamic> get dados => widget.auditoria.dados;

  @override
  void dispose() {
    pesquisaController.dispose();
    super.dispose();
  }

  String texto(dynamic valor) {
    if (valor == null || valor.toString().isEmpty) {
      return 'Não informado';
    }

    return valor.toString();
  }

  Map<String, dynamic> converterMapa(dynamic valor) {
    if (valor is Map<String, dynamic>) return valor;

    if (valor is Map) {
      return valor.map(
        (chave, valor) => MapEntry(chave.toString(), valor),
      );
    }

    return {};
  }

  Future<void> carregarRegistros() async {
    if (carregandoRegistros || registrosCarregados) return;

    final arquivo = widget.auditoria.arquivoRegistros;

    setState(() {
      carregandoRegistros = true;
      erroRegistros = null;
    });

    try {
      if (!await arquivo.exists()) {
        throw const FileSystemException(
          'O arquivo registros.jsonl não foi encontrado.',
        );
      }

      final encontrados = <Map<String, dynamic>>[];

      await for (final linha in arquivo
          .openRead()
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        if (linha.trim().isEmpty) continue;

        try {
          final registro = jsonDecode(linha);

          if (registro is Map) {
            encontrados.add(converterMapa(registro));
          }
        } catch (_) {
          // Ignora somente a linha corrompida e continua a leitura.
        }
      }

      registros = encontrados;
      registrosCarregados = true;
    } catch (e) {
      erroRegistros = 'Erro ao ler os registros: $e';
    }

    if (!mounted) return;

    setState(() {
      carregandoRegistros = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final grupos = converterMapa(dados['grupos']);
    final atributos = converterMapa(dados['atributos_encontrados']);
    final protocolos = converterMapa(dados['protocolos_encontrados']);

    final registrosFiltrados = registros.where((registro) {
      if (filtro.isEmpty) return true;

      final nome = texto(registro['nome']).toLowerCase();
      final grupo = texto(registro['grupo']).toLowerCase();

      return nome.contains(filtro) || grupo.contains(filtro);
    }).toList();

    return Scaffold(
      backgroundColor: fundo,
      appBar: AppBar(
        backgroundColor: painel,
        foregroundColor: Colors.white,
        title: const Text('RELATÓRIO DA AUDITORIA'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _secao('RESUMO'),
          _campo('Status', dados['status']),
          _campo('Etapa', dados['etapa']),
          _campo('Início UTC', dados['inicio_utc']),
          _campo('Duração (segundos)', dados['duracao_segundos']),
          _campo('Total de registros', dados['total_registros']),
          _campo('Registros inválidos', dados['registros_invalidos']),
          _campo('Linhas lidas', dados['linhas_lidas']),
          _campo('Código HTTP', dados['codigo_http']),
          _campo('Content-Type', dados['content_type']),
          _campo('URL final da resposta', dados['url_resposta_final']),
          _campo('Classificação aplicada', dados['classificacao_aplicada']),
          _campo('SQLite utilizado', dados['sqlite_utilizado']),

          _secao('GRUPOS ENCONTRADOS'),
          if (grupos.isEmpty)
            _aviso('Nenhum grupo registrado.')
          else
            ...grupos.entries.map(
              (item) => _campo(item.key, item.value),
            ),

          _secao('ATRIBUTOS ENCONTRADOS'),
          if (atributos.isEmpty)
            _aviso('Nenhum atributo registrado.')
          else
            ...atributos.entries.map(
              (item) => _campo(item.key, item.value),
            ),

          _secao('PROTOCOLOS ENCONTRADOS'),
          if (protocolos.isEmpty)
            _aviso('Nenhum protocolo registrado.')
          else
            ...protocolos.entries.map(
              (item) => _campo(item.key, item.value),
            ),

          _secao('ERROS DA AUDITORIA'),
          _campo('Tipo', dados['erro_tipo']),
          _campo('Mensagem', dados['erro_mensagem']),
          _campo('Etapa da falha', dados['etapa']),
          _campo('Linha do erro', dados['linha_erro']),

          _secao('REGISTROS INDIVIDUAIS'),

          if (!registrosCarregados && !carregandoRegistros)
            ElevatedButton.icon(
              onPressed: carregarRegistros,
              icon: const Icon(Icons.list_alt),
              label: Text(
                erroRegistros == null
                    ? 'CARREGAR REGISTROS'
                    : 'TENTAR NOVAMENTE',
              ),
            ),

          if (carregandoRegistros)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: CircularProgressIndicator(color: verde),
              ),
            ),

          if (erroRegistros != null)
            Text(
              erroRegistros!,
              style: const TextStyle(color: Colors.redAccent),
            ),

          if (registrosCarregados && registros.isEmpty)
            _aviso('Nenhum registro válido foi encontrado no arquivo.'),

          if (registros.isNotEmpty) ...[
            Text(
              '${registros.length} registros lidos do arquivo JSONL',
              style: const TextStyle(
                color: verde,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: pesquisaController,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Pesquisar canal ou grupo',
                hintStyle: const TextStyle(color: Colors.white54),
                prefixIcon: const Icon(Icons.search, color: verde),
                filled: true,
                fillColor: painel,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onChanged: (valor) {
                setState(() {
                  filtro = valor.trim().toLowerCase();
                });
              },
            ),
            const SizedBox(height: 12),
            Text(
              '${registrosFiltrados.length} resultados',
              style: const TextStyle(color: Colors.white70),
            ),
            ...registrosFiltrados.map(_cartaoRegistro),
          ],
        ],
      ),
    );
  }

  Widget _secao(String titulo) {
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 10),
      child: Text(
        titulo,
        style: const TextStyle(
          color: verde,
          fontSize: 15,
          fontWeight: FontWeight.bold,
          letterSpacing: 1,
        ),
      ),
    );
  }

  Widget _campo(String titulo, dynamic valor) {
    if (valor == null) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: painel,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titulo,
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 4),
          SelectableText(
            valor is Map || valor is List
                ? const JsonEncoder.withIndent('  ').convert(valor)
                : valor.toString(),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _aviso(String mensagem) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        mensagem,
        style: const TextStyle(color: Colors.white54),
      ),
    );
  }

  Widget _cartaoRegistro(Map<String, dynamic> registro) {
    final atributos = converterMapa(registro['atributos']);

    return Card(
      color: painel,
      margin: const EdgeInsets.only(bottom: 10),
      child: ExpansionTile(
        iconColor: verde,
        collapsedIconColor: Colors.white54,
        title: Text(
          texto(registro['nome']),
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Text(
          'Grupo: ${texto(registro['grupo'])}  |  '
          'Protocolo: ${texto(registro['protocolo'])}',
          style: const TextStyle(
            color: Colors.white60,
            fontSize: 12,
          ),
        ),
        children: [
          _campo('Número do registro', registro['numero_registro']),
          _campo('Linha EXTINF', registro['linha_extinf']),
          _campo('Linha URL', registro['linha_url']),
          _campo('Protocolo', registro['protocolo']),
          _campo('Atributos', atributos),
          _campo('EXTINF original', registro['extinf_original']),
          _campo('URL original', registro['url_original']),
        ],
      ),
    );
  }
}
