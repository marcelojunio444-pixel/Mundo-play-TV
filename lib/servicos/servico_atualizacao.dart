import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class AtualizacaoDisponivel {
  final int codigo;
  final String versao;
  final String apkUrl;
  final String sha256;
  final String notas;

  const AtualizacaoDisponivel({
    required this.codigo,
    required this.versao,
    required this.apkUrl,
    required this.sha256,
    required this.notas,
  });

  bool get possuiIntegridadeValida =>
      RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(sha256);
}

class ServicoAtualizacao {
  static const _canal = MethodChannel('mundo_play_tv/atualizacao');
  static const _urlMetadados =
      'https://raw.githubusercontent.com/marcelojunio444-pixel/'
      'Mundo-play-TV/codex/revisao-funcional-2026-12-20/latest.json';

  final http.Client _cliente;

  ServicoAtualizacao({http.Client? cliente})
      : _cliente = cliente ?? http.Client();

  Future<AtualizacaoDisponivel?> verificar() async {
    final pacote = await PackageInfo.fromPlatform();
    final resposta = await _cliente
        .get(Uri.parse(_urlMetadados))
        .timeout(const Duration(seconds: 15));

    if (resposta.statusCode != HttpStatus.ok) {
      throw HttpException(
        'Servidor de atualização respondeu HTTP ${resposta.statusCode}.',
      );
    }

    final dados = jsonDecode(resposta.body);
    if (dados is! Map<String, dynamic>) {
      throw const FormatException('Metadados de atualização inválidos.');
    }

    final codigo = dados['versionCode'];
    final versao = dados['versionName'];
    final apkUrl = dados['apkUrl'];
    final hash = dados['sha256'];
    final notas = dados['notes'];

    if (codigo is! int ||
        versao is! String ||
        apkUrl is! String ||
        hash is! String ||
        notas is! String) {
      throw const FormatException('Metadados incompletos.');
    }

    final uri = Uri.tryParse(apkUrl);
    if (uri == null || uri.scheme != 'https' || !uri.hasAuthority) {
      throw const FormatException('Endereço do APK não é HTTPS válido.');
    }

    final codigoAtual = int.tryParse(pacote.buildNumber) ?? 0;
    if (codigo <= codigoAtual) return null;

    return AtualizacaoDisponivel(
      codigo: codigo,
      versao: versao,
      apkUrl: apkUrl,
      sha256: hash.toLowerCase(),
      notas: notas,
    );
  }

  Future<File> baixar(AtualizacaoDisponivel atualizacao) async {
    if (!atualizacao.possuiIntegridadeValida) {
      throw const FormatException(
        'A atualização ainda não possui SHA-256 válido publicado.',
      );
    }

    final uri = Uri.parse(atualizacao.apkUrl);
    final requisicao = http.Request('GET', uri);
    final resposta = await _cliente
        .send(requisicao)
        .timeout(const Duration(seconds: 30));

    if (resposta.statusCode != HttpStatus.ok) {
      throw HttpException('Falha ao baixar APK: HTTP ${resposta.statusCode}.');
    }

    final diretorio = await getApplicationSupportDirectory();
    final temporario = File('${diretorio.path}/mundo_play_tv_update.apk.part');
    final destino = File('${diretorio.path}/mundo_play_tv_update.apk');

    if (await temporario.exists()) await temporario.delete();

    final arquivoSink = temporario.openWrite();
    final fluxoHash = StreamController<List<int>>();
    final hashCalculadoFuture = sha256.bind(fluxoHash.stream);

    try {
      await for (final bloco in resposta.stream) {
        arquivoSink.add(bloco);
        fluxoHash.add(bloco);
      }
      await arquivoSink.flush();
      await arquivoSink.close();
      await fluxoHash.close();

      final hashCalculado = (await hashCalculadoFuture).toString().toLowerCase();
      if (hashCalculado != atualizacao.sha256) {
        await temporario.delete();
        throw const FormatException(
          'O SHA-256 do APK não confere. A instalação foi cancelada.',
        );
      }

      if (await destino.exists()) await destino.delete();
      return await temporario.rename(destino.path);
    } catch (_) {
      await fluxoHash.close();
      await arquivoSink.close();
      if (await temporario.exists()) await temporario.delete();
      rethrow;
    }
  }

  Future<bool> instalar(File apk) async {
    return await _canal.invokeMethod<bool>(
          'instalarApk',
          {'caminho': apk.path},
        ) ??
        false;
  }

  void dispose() => _cliente.close();
}
