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
