import 'package:flutter_test/flutter_test.dart';
import 'package:mundo_play_tv/playlist/classificador_conteudo.dart';

void main() {
  group('ClassificadorConteudo - transmissões 24 horas', () {
    final classificador = ClassificadorConteudo();

    test('classifica 24H DORAMAS como canal, não como série', () {
      final resultado = classificador.classificar(
        nome: 'DORAMAS 24 HORAS',
        grupo: '24H DORAMAS',
        url: 'https://stream.example/doramas.m3u8',
      );

      expect(resultado.categoria, CategoriaClassificada.canal);
    });

    test('classifica 24H ANIMES como canal, não como série', () {
      final resultado = classificador.classificar(
        nome: 'ANIMES 24 HORAS',
        grupo: '24H ANIMES',
        url: 'https://stream.example/animes.m3u8',
      );

      expect(resultado.categoria, CategoriaClassificada.canal);
    });

    test('reconhece grupo M3U de canais em chinês', () {
      final resultado = classificador.classificar(
        nome: 'MILF',
        grupo: '成人频道',
        url: 'https://cdn.example/milf.m3u8',
      );

      expect(resultado.categoria, CategoriaClassificada.canal);
    });

    test('reconhece subdomínio live sem grupo-title', () {
      final resultado = classificador.classificar(
        nome: 'MyCamTV MILF',
        url: 'http://live.example.com/milf.m3u8',
      );

      expect(resultado.categoria, CategoriaClassificada.canal);
    });

    test('não trata qualquer m3u8 como canal automaticamente', () {
      final resultado = classificador.classificar(
        nome: 'Conteúdo desconhecido',
        url: 'https://cdn.example/content.m3u8',
      );

      expect(resultado.categoria, CategoriaClassificada.naoClassificado);
    });


    test('interpreta tipos declarados pelo servidor em formatos variados', () {
      final casos = <MapEntry<Map<String, String>, CategoriaClassificada>>[
        const MapEntry({'tvg-type': 'movie'}, CategoriaClassificada.filme),
        const MapEntry({'content_type': 'TV Series'}, CategoriaClassificada.serie),
        const MapEntry({'stream-type': 'linear'}, CategoriaClassificada.canal),
        const MapEntry({'media-type': 'radio station'}, CategoriaClassificada.radio),
      ];

      for (final caso in casos) {
        final resultado = classificador.classificar(
          nome: 'Conteúdo recebido do servidor',
          url: 'https://cdn.example/opaque/resource',
          atributos: caso.key,
        );
        expect(resultado.categoria, caso.value);
      }
    });

    test('reconhece grupo em idioma não latino sem depender do host', () {
      final resultado = classificador.classificar(
        nome: 'Canal internacional',
        grupo: '成人频道',
        url: 'https://cdn.example/stream/opaque',
      );
      expect(resultado.categoria, CategoriaClassificada.canal);
    });

    test('não escolhe uma categoria quando o tipo declarado é ambíguo', () {
      final resultado = classificador.classificar(
        nome: 'Conteúdo',
        url: 'https://cdn.example/opaque/resource',
        atributos: const {'content-type': 'movie / series'},
      );
      expect(resultado.categoria, CategoriaClassificada.naoClassificado);
    });

    test('preserva episódio real como série', () {
      final resultado = classificador.classificar(
        nome: 'Sweet Home S01E02',
        grupo: 'Séries',
        url: 'https://stream.example/series/sweet-home-s01e02.mkv',
      );

      expect(resultado.categoria, CategoriaClassificada.serie);
    });
  });
}
