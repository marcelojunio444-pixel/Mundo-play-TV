
import 'package:flutter_test/flutter_test.dart';
import 'package:mundo_play_tv/playlist/analisador_playlist.dart';

void main() {
  group('Testes do Analisador de Playlist', () {
    late AnalisadorPlaylist analisador;

    setUp(() {
      analisador = AnalisadorPlaylist();
    });

    test('Deve identificar corretamente um canal de TV', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 tvg-id="canal1" group-title="Canais",Canal de Teste HD
https://exemplo.com/live/canal1.m3u8
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.canais.length, 1);
      expect(resultado.filmes, isEmpty);
      expect(resultado.series, isEmpty);
      expect(resultado.naoClassificados, isEmpty);
      expect(resultado.canais.first.nome, 'Canal de Teste HD');
      expect(resultado.canais.first.tipo, TipoConteudo.canal);
    });

    test('Deve identificar uma rádio pelo grupo e caminho da URL', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 group-title="Rádios",Rádio de Teste
https://exemplo.com/radio/teste.aac
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.radios.length, 1);
      expect(resultado.radios.single.tipo, TipoConteudo.radio);
      expect(resultado.canais, isEmpty);
    });

    test('Não deve classificar MTV como rádio apenas pelo nome', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 group-title="Canais",MTV
https://exemplo.com/live/mtv
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.canais.length, 1);
      expect(resultado.radios, isEmpty);
      expect(resultado.canais.single.tipo, TipoConteudo.canal);
    });

    test('Grupo 24H ANIMES deve ser Live TV, não Série', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 group-title="24H ANIMES",Anime 24 Horas
https://exemplo.com/live/anime-24h.m3u8
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.canais.length, 1);
      expect(resultado.series, isEmpty);
      expect(resultado.filmes, isEmpty);
      expect(resultado.naoClassificados, isEmpty);
      expect(resultado.canais.single.tipo, TipoConteudo.canal);
    });

    test('Deve preservar stream RTSP para catálogo mesmo sem suporte do player', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 group-title="Canais",Canal RTSP
rtsp://stream.exemplo.com:554/live/canal
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.total, 1);
      expect(resultado.canais.single.url, 'rtsp://stream.exemplo.com:554/live/canal');
      expect(resultado.naoClassificados, isEmpty);
    });

    test('Deve reconhecer grupos de provedores com nomes variados', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 group-title="24H DORAMAS",Drama S01E02
https://exemplo.com/series/drama/episodio.mp4
#EXTINF:-1 group-title="Longas Metragens",Filme Brasileiro
https://exemplo.com/vod/filme.mp4
#EXTINF:-1 group-title="Web Radio FM",Estação Musical
https://exemplo.com/radio/estacao.aac
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.series.length, 1);
      expect(resultado.filmes.length, 1);
      expect(resultado.radios.length, 1);
      expect(resultado.naoClassificados, isEmpty);
    });

    test('Deve reconhecer formatos alternativos de episódio', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 group-title="Conteúdo",Minha Série S02 EP 013
https://exemplo.com/series/minha-serie/episodio.mp4
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.series.single.temporada, 2);
      expect(resultado.series.single.episodio, 13);
    });

    test('Deve identificar corretamente um filme', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 group-title="Filmes",Filme de Teste 2025
https://exemplo.com/movie/filme123.mp4
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.filmes.length, 1);
      expect(resultado.canais, isEmpty);
      expect(resultado.series, isEmpty);
      expect(resultado.naoClassificados, isEmpty);
      expect(resultado.filmes.first.tipo, TipoConteudo.filme);
    });

    test('Deve identificar uma série e extrair temporada e episódio', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 group-title="Séries",Minha Série S01E02
https://exemplo.com/series/minha-serie/temporada1/episodio2.mp4
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.series.length, 1);
      expect(resultado.canais, isEmpty);
      expect(resultado.filmes, isEmpty);
      expect(resultado.naoClassificados, isEmpty);

      final serie = resultado.series.first;

      expect(serie.tipo, TipoConteudo.serie);
      expect(serie.temporada, 1);
      expect(serie.episodio, 2);
    });

    test('Não deve classificar como filme um conteúdo com sinais conflitantes', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 group-title="Filmes",Conteúdo S01E02
https://exemplo.com/movie/conteudo.mp4
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.filmes, isEmpty);
      expect(resultado.series, isEmpty);
      expect(resultado.naoClassificados.length, 1);
    });

    test('Deve rejeitar uma URL inválida', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 group-title="Canais",Canal Inválido
endereco-invalido
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.total, 0);
      expect(resultado.linhasInvalidas, greaterThan(0));
    });

    test('Deve deixar conteúdo sem evidências suficientes como não classificado', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1,Conteúdo Desconhecido
https://exemplo.com/conteudo/arquivo
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.canais, isEmpty);
      expect(resultado.filmes, isEmpty);
      expect(resultado.series, isEmpty);
      expect(resultado.naoClassificados.length, 1);
      expect(
        resultado.naoClassificados.first.tipo,
        TipoConteudo.naoClassificado,
      );
    });

    test('Não deve misturar canais e filmes quando os grupos entram em conflito', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 group-title="TV | Filmes",Conteúdo Ambíguo
https://exemplo.com/conteudo/arquivo
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.canais, isEmpty);
      expect(resultado.filmes, isEmpty);
      expect(resultado.naoClassificados.length, 1);
    });

    test('Deve aceitar BOM no início da playlist', () {
      const playlist = '\uFEFF#EXTM3U\n'
          '#EXTINF:-1 group-title="Canais",Canal com BOM\n'
          'https://exemplo.com/live/canal.m3u8';

      final resultado = analisador.analisar(playlist);

      expect(resultado.total, 1);
      expect(resultado.canais.length, 1);
      expect(resultado.canais.first.nome, 'Canal com BOM');
    });

    test('Deve interpretar atributos com aspas simples e duplas', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 tvg-id="canal.teste" tvg-name='Nome, alternativo' group-title='Categoria, especial',Conteúdo Desconhecido
https://exemplo.com/conteudo/arquivo
''';

      final resultado = analisador.analisar(playlist);
      final item = resultado.canais.single;

      expect(item.tipo, TipoConteudo.canal);
      expect(item.tvgId, 'canal.teste');
      expect(item.tvgName, 'Nome, alternativo');
      expect(item.grupo, 'Categoria, especial');
      expect(item.atributos['tvg-name'], 'Nome, alternativo');
      expect(item.atributos['group-title'], 'Categoria, especial');
    });

    test('Deve preservar vírgulas no nome do conteúdo', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1,Conteúdo Desconhecido, edição especial
https://exemplo.com/conteudo/arquivo
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.naoClassificados.single.nome,
          'Conteúdo Desconhecido, edição especial');
    });

    test('Deve contabilizar EXTINF consecutivos sem URL', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1,Primeiro conteúdo
#EXTINF:-1,Segundo conteúdo
https://exemplo.com/conteudo/arquivo
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.total, 1);
      expect(resultado.linhasInvalidas, 1);
      expect(
        resultado.naoClassificados.single.nome,
        'Segundo conteúdo',
      );
    });

    test('Deve contabilizar EXTINF sem URL no final da playlist', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1,Conteúdo válido
https://exemplo.com/conteudo/arquivo
#EXTINF:-1,Conteúdo sem URL
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.total, 1);
      expect(resultado.linhasInvalidas, 1);
    });

    test('Deve manter listas e atributos imutáveis', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 tvg-id="teste" group-title="Categoria",Conteúdo Desconhecido
https://exemplo.com/conteudo/arquivo
''';

      final resultado = analisador.analisar(playlist);
      final item = resultado.naoClassificados.single;

      expect(
        () => resultado.naoClassificados.clear(),
        throwsUnsupportedError,
      );

      expect(
        () => item.atributos.clear(),
        throwsUnsupportedError,
      );
    });

    test('Deve contabilizar corretamente registros válidos e inválidos', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1,Primeiro conteúdo
https://exemplo.com/conteudo/primeiro
#EXTINF:-1,Segundo conteúdo
endereco-invalido
#EXTINF:-1,Terceiro conteúdo
https://exemplo.com/conteudo/terceiro
''';

      final resultado = analisador.analisar(playlist);

      expect(resultado.total, 2);
      expect(resultado.linhasInvalidas, 1);
      expect(resultado.total,
          resultado.canais.length +
              resultado.filmes.length +
              resultado.series.length +
              resultado.naoClassificados.length);
    });

    test('Deve reconhecer canal por metadados M3U sem caminho específico', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 tvg-id="news.br" tvg-name="Canal News" tvg-logo="https://cdn.exemplo.com/news.png" group-title="Entretenimento",Canal News
https://cdn.exemplo.com/stream/opaque-123
''';
      final resultado = analisador.analisar(playlist);
      expect(resultado.canais.length, 1);
      expect(resultado.naoClassificados, isEmpty);
    });

    test('Deve reconhecer canal quando tvg-id e tvg-name estão presentes sem logo', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 tvg-id="news.br" tvg-name="Canal News" group-title="Entretenimento",Canal News
https://cdn.exemplo.com/stream/opaque-no-logo
''';
      final resultado = analisador.analisar(playlist);
      expect(resultado.canais.length, 1);
      expect(resultado.naoClassificados, isEmpty);
    });

    test('MTV com metadados de canal não deve ser classificada como rádio', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 tvg-id="mtv.br" tvg-name="MTV" tvg-logo="https://cdn.exemplo.com/mtv.png" group-title="Música",MTV
https://cdn.exemplo.com/stream/mtv-opaque
''';
      final resultado = analisador.analisar(playlist);
      expect(resultado.canais.length, 1);
      expect(resultado.radios, isEmpty);
    });

    test('Deve reconhecer rádio explicitamente identificado no nome', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 group-title="Áudio",Rádio Horizonte FM
https://cdn.exemplo.com/audio/live-stream
''';
      final resultado = analisador.analisar(playlist);
      expect(resultado.radios.length, 1);
      expect(resultado.canais, isEmpty);
    });

    test('Evidência explícita de rádio prevalece sobre metadados EPG genéricos', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 tvg-id="radio.horizonte" tvg-name="Rádio Horizonte" tvg-logo="https://cdn.exemplo.com/radio.png" group-title="Áudio",Rádio Horizonte
https://cdn.exemplo.com/audio/opaque-stream
''';
      final resultado = analisador.analisar(playlist);
      expect(resultado.radios.length, 1);
      expect(resultado.canais, isEmpty);
      expect(resultado.naoClassificados, isEmpty);
    });

    test('Metadados EPG genéricos não podem transformar filme em não classificado', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 tvg-id="movie.123" tvg-name="Filme 123" group-title="Filmes",Filme sem caminho explícito
https://cdn.exemplo.com/stream/opaque-movie
''';
      final resultado = analisador.analisar(playlist);
      expect(resultado.filmes.length, 1);
      expect(resultado.naoClassificados, isEmpty);
      expect(resultado.canais, isEmpty);
    });

    test('Metadados EPG genéricos não podem transformar série em não classificada', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 tvg-id="series.123" tvg-name="Série 123" group-title="Séries",Série sem caminho explícito
https://cdn.exemplo.com/stream/opaque-series
''';
      final resultado = analisador.analisar(playlist);
      expect(resultado.series.length, 1);
      expect(resultado.naoClassificados, isEmpty);
      expect(resultado.canais, isEmpty);
    });


    test('usa #EXTGRP quando group-title do EXTINF está vazio', () {
      final item = analisador.analisarRegistro(
        '#EXTINF:-1 group-title="",Canal recebido do servidor',
        'https://cdn.example/opaque/stream',
        diretivas: const {'group-title': 'Channels'},
      );

      expect(item, isNotNull);
      expect(item!.grupo, 'Channels');
      expect(item.tipo, TipoConteudo.canal);
    });

    test('Deve preservar grupo e cabeçalhos recebidos como diretivas M3U', () {
      final item = analisador.analisarRegistro(
        '#EXTINF:-1,Canal com cabeçalhos',
        'https://cdn.exemplo.com/stream/opaque',
        diretivas: const {
          'group-title': 'Canais',
          'http-user-agent': 'MundoPlayTV-Test/1.0',
          'http-referer': 'https://provedor.exemplo/',
        },
      );
      expect(item, isNotNull);
      expect(item!.grupo, 'Canais');
      expect(item.atributos['http-user-agent'], 'MundoPlayTV-Test/1.0');
      expect(item.atributos['http-referer'], 'https://provedor.exemplo/');
      expect(item.tipo, TipoConteudo.canal);
    });
  });
}
