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
