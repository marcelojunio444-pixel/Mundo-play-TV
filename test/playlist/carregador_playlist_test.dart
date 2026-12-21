
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mundo_play_tv/playlist/analisador_playlist.dart';
import 'package:mundo_play_tv/playlist/carregador_playlist.dart';

class ClienteHttpFalso extends http.BaseClient {
  final Future<http.StreamedResponse> Function(
    http.BaseRequest requisicao,
  ) executar;

  bool encerrado = false;

  ClienteHttpFalso(this.executar);

  @override
  Future<http.StreamedResponse> send(
    http.BaseRequest requisicao,
  ) {
    if (encerrado) {
      throw http.ClientException('Cliente encerrado.');
    }

    return executar(requisicao);
  }

  @override
  void close() {
    encerrado = true;
  }
}

http.StreamedResponse criarResposta(
  String conteudo, {
  int status = 200,
  String contentType = 'application/x-mpegURL; charset=utf-8',
}) {
  return http.StreamedResponse(
    Stream<List<int>>.value(utf8.encode(conteudo)),
    status,
    headers: {'content-type': contentType},
  );
}

void main() {
  group('Testes do Carregador de Playlist', () {
    test('Deve rejeitar endereço vazio', () async {
      final cliente = ClienteHttpFalso(
        (_) async => criarResposta(''),
      );
      final carregador = CarregadorPlaylist(cliente: cliente);

      await expectLater(
        carregador.carregar('').toList(),
        throwsA(isA<ErroCarregamentoPlaylist>()),
      );

      carregador.dispose();
    });

    test('Deve rejeitar endereço que não utiliza HTTP ou HTTPS', () async {
      final cliente = ClienteHttpFalso(
        (_) async => criarResposta(''),
      );
      final carregador = CarregadorPlaylist(cliente: cliente);

      await expectLater(
        carregador.carregar('ftp://exemplo.com/lista.m3u').toList(),
        throwsA(isA<ErroCarregamentoPlaylist>()),
      );

      carregador.dispose();
    });

    test('Deve carregar e classificar conteúdos da playlist', () async {
      final cliente = ClienteHttpFalso(
        (_) async => criarResposta('''
#EXTM3U
#EXTINF:-1 group-title="Canais",Canal de Teste
https://exemplo.com/live/canal.m3u8
#EXTINF:-1 group-title="Filmes",Filme de Teste
https://exemplo.com/movie/filme.mp4
'''),
      );
      final carregador = CarregadorPlaylist(cliente: cliente);

      final itens = await carregador
          .carregar('https://exemplo.com/lista.m3u')
          .toList();

      expect(itens.length, 2);
      expect(itens[0].nome, 'Canal de Teste');
      expect(itens[0].tipo, TipoConteudo.canal);
      expect(itens[1].nome, 'Filme de Teste');
      expect(itens[1].tipo, TipoConteudo.filme);

      carregador.dispose();
    });

    test('Deve preservar diretivas M3U e cabeçalhos por transmissão', () async {
      final cliente = ClienteHttpFalso(
        (_) async => criarResposta('''
#EXTM3U
#EXTINF:-1,Canal com metadados de reprodução
#EXTGRP:Canais
#EXTVLCOPT:http-user-agent=PlayerCompat/2.0
#EXTVLCOPT:http-referrer=https://portal.exemplo/
#EXTHTTP:{"Origin":"https://portal.exemplo","Cookie":"sessao=abc"}
https://cdn.exemplo.com/live/canal.m3u8
'''),
      );
      final carregador = CarregadorPlaylist(cliente: cliente);

      final itens = await carregador
          .carregar('https://exemplo.com/lista.m3u')
          .toList();

      expect(itens, hasLength(1));
      expect(itens.single.tipo, TipoConteudo.canal);
      expect(itens.single.grupo, 'Canais');
      expect(itens.single.atributos['http-user-agent'], 'PlayerCompat/2.0');
      expect(itens.single.atributos['http-referrer'], 'https://portal.exemplo/');
      expect(itens.single.atributos['http-origin'], 'https://portal.exemplo');
      expect(itens.single.atributos['http-cookie'], 'sessao=abc');

      carregador.dispose();
    });

    test('Deve preservar diretivas M3U adicionais sem descartá-las', () async {
      final cliente = ClienteHttpFalso(
        (_) async => criarResposta('''
#EXTM3U
#EXTINF:-1 tvg-type="movie",Filme com metadados extras
#EXTALB:Álbum original
#EXTART:Artista original
#EXTGENRE:Documentário
#EXTVENDOR:campo específico do provedor
https://cdn.exemplo.com/movie/item.mp4
'''),
      );
      final carregador = CarregadorPlaylist(cliente: cliente);
      final itens = await carregador
          .carregar('https://exemplo.com/lista.m3u')
          .toList();

      expect(itens, hasLength(1));
      expect(itens.single.tipo, TipoConteudo.filme);
      expect(itens.single.atributos['m3u-extalb'], 'Álbum original');
      expect(itens.single.atributos['m3u-extart'], 'Artista original');
      expect(itens.single.atributos['m3u-extgenre'], 'Documentário');
      expect(
        itens.single.atributos['m3u-extvendor'],
        'campo específico do provedor',
      );
      carregador.dispose();
    });

    test('Tipo explícito do provedor prevalece sobre grupo conflitante', () async {
      final cliente = ClienteHttpFalso(
        (_) async => criarResposta('''
#EXTM3U
#EXTINF:-1 tvg-type="movie" group-title="Live TV",Item declarado como filme
https://cdn.exemplo.com/arquivo.mp4
'''),
      );
      final carregador = CarregadorPlaylist(cliente: cliente);
      final itens = await carregador
          .carregar('https://exemplo.com/lista.m3u')
          .toList();

      expect(itens, hasLength(1));
      expect(itens.single.tipo, TipoConteudo.filme);
      carregador.dispose();
    });

    test('Deve enviar requisição GET com cabeçalhos esperados', () async {
      http.BaseRequest? requisicaoRecebida;

      final cliente = ClienteHttpFalso((requisicao) async {
        requisicaoRecebida = requisicao;
        return criarResposta('''
#EXTM3U
#EXTINF:-1,Conteúdo Desconhecido
https://exemplo.com/conteudo/arquivo
''');
      });
      final carregador = CarregadorPlaylist(cliente: cliente);

      await carregador
          .carregar('https://exemplo.com/lista.m3u')
          .toList();

      expect(requisicaoRecebida?.method, 'GET');
      expect(
        requisicaoRecebida?.headers['User-Agent'],
        'MundoPlayTV/1.0',
      );
      expect(
        requisicaoRecebida?.headers['Accept'],
        contains('application/x-mpegURL'),
      );

      carregador.dispose();
    });

    test('Deve informar erro quando o servidor retorna HTTP 500', () async {
      final cliente = ClienteHttpFalso(
        (_) async => criarResposta('', status: 500),
      );
      final carregador = CarregadorPlaylist(cliente: cliente);

      await expectLater(
        carregador
            .carregar('https://exemplo.com/lista.m3u')
            .toList(),
        throwsA(
          isA<ErroCarregamentoPlaylist>().having(
            (erro) => erro.mensagem,
            'mensagem',
            contains('500'),
          ),
        ),
      );

      carregador.dispose();
    });

    test('Deve rejeitar resposta sem conteúdos válidos', () async {
      final cliente = ClienteHttpFalso(
        (_) async => criarResposta('#EXTM3U\n# comentário'),
      );
      final carregador = CarregadorPlaylist(cliente: cliente);

      await expectLater(
        carregador
            .carregar('https://exemplo.com/lista.m3u')
            .toList(),
        throwsA(isA<ErroCarregamentoPlaylist>()),
      );

      carregador.dispose();
    });

    test('Deve interpretar conteúdo codificado em Latin-1', () async {
      final conteudo = latin1.encode('''
#EXTM3U
#EXTINF:-1,Conteúdo Desconhecido
https://exemplo.com/conteudo/arquivo
''');

      final cliente = ClienteHttpFalso(
        (_) async => http.StreamedResponse(
          Stream<List<int>>.value(conteudo),
          200,
          headers: {
            'content-type': 'audio/mpegurl; charset=iso-8859-1',
          },
        ),
      );
      final carregador = CarregadorPlaylist(cliente: cliente);

      final itens = await carregador
          .carregar('https://exemplo.com/lista.m3u')
          .toList();

      expect(itens.length, 1);
      expect(itens.first.nome, 'Conteúdo Desconhecido');

      carregador.dispose();
    });

    test('Deve entregar conteúdos progressivamente', () async {
      final controlador = StreamController<List<int>>();

      final cliente = ClienteHttpFalso(
        (_) async => http.StreamedResponse(
          controlador.stream,
          200,
          headers: {
            'content-type': 'application/x-mpegURL; charset=utf-8',
          },
        ),
      );
      final carregador = CarregadorPlaylist(cliente: cliente);

      final iterador = StreamIterator<ItemPlaylist>(
        carregador.carregar('https://exemplo.com/lista.m3u'),
      );

      final primeiroMovimento = iterador.moveNext();

      controlador.add(utf8.encode('''
#EXTM3U
#EXTINF:-1 group-title="Canais",Primeiro Canal
https://exemplo.com/live/primeiro.m3u8
'''));

      expect(
        await primeiroMovimento.timeout(
          const Duration(seconds: 2),
        ),
        isTrue,
      );
      expect(iterador.current.nome, 'Primeiro Canal');

      final segundoMovimento = iterador.moveNext();

      controlador.add(utf8.encode('''
#EXTINF:-1 group-title="Filmes",Segundo Conteúdo
https://exemplo.com/movie/segundo.mp4
'''));

      expect(
        await segundoMovimento.timeout(
          const Duration(seconds: 2),
        ),
        isTrue,
      );
      expect(iterador.current.nome, 'Segundo Conteúdo');

      final finalizacao = iterador.moveNext();
      await controlador.close();

      expect(await finalizacao, isFalse);

      await iterador.cancel();
      carregador.dispose();
    });

    test('Deve converter erro de conexão em erro de carregamento', () async {
      final cliente = ClienteHttpFalso(
        (_) async {
          throw http.ClientException('Falha simulada');
        },
      );
      final carregador = CarregadorPlaylist(cliente: cliente);

      await expectLater(
        carregador
            .carregar('https://exemplo.com/lista.m3u')
            .toList(),
        throwsA(isA<ErroCarregamentoPlaylist>()),
      );

      carregador.dispose();
    });

    test('Não deve fechar cliente HTTP fornecido externamente', () {
      final cliente = ClienteHttpFalso(
        (_) async => criarResposta(''),
      );
      final carregador = CarregadorPlaylist(cliente: cliente);

      carregador.dispose();

      expect(cliente.encerrado, isFalse);

      cliente.close();

      expect(cliente.encerrado, isTrue);
    });
  });
}
