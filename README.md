# Mundo Play TV

Aplicativo Flutter para Android, com interface adaptável a celulares, tablets e Android TV.

## Estado do projeto

O projeto está em revisão funcional. A compilação e os testes automatizados verificam a integridade do código, mas **não substituem o teste no aparelho com uma playlist real**. Importações grandes, compatibilidade com provedores e reprodução precisam ser validadas em dispositivos reais antes de qualquer declaração de estabilidade.

## Arquitetura atual

- Flutter/Dart para interface e lógica do aplicativo.
- SQLite local para catálogo, favoritos e histórico.
- Importação M3U por fluxo (stream), com processamento progressivo e gravação em lotes.
- Catálogos versionados: o catálogo ativo é preservado enquanto uma nova importação é preparada.
- Consultas paginadas por cursor para evitar carregar o catálogo inteiro na memória.
- Armazenamento seguro de credenciais com `flutter_secure_storage`.
- Autenticação Xtream com conversão para o fluxo de importação M3U Plus.
- Reprodução baseada atualmente em `video_player`.

## Importação e banco de dados

A importação atual grava lotes de 500 registros e usa SQLite com WAL. O tamanho do lote é um parâmetro de implementação, não uma garantia de desempenho universal.

O banco principal está em `lib/banco_dados.dart`. O esquema atual usa catálogo versionado, itens de playlist e registros de interação do usuário. Alterações de esquema devem incluir migração compatível com bancos já instalados.

A interface trabalha com páginas limitadas de registros e consulta o banco conforme a navegação. O desempenho com listas de 250 mil a 500 mil itens ainda precisa ser medido no aparelho de destino.

## Recursos implementados no código

- Login por lista M3U e autenticação Xtream.
- Classificação de canais, rádios, filmes, séries e itens não classificados.
- Catálogo paginado, favoritos e histórico.
- PIN parental para grupos adultos.
- Detalhes de filmes e consulta de episódios armazenados no catálogo.
- Avanço automático para o próximo episódio ao concluir a reprodução.

A disponibilidade de metadados depende do conteúdo fornecido pelo provedor.

## Atualização do aplicativo

A Home verifica a versão publicada ao abrir e quando o aplicativo retorna ao primeiro plano. O APK só é baixado após ação do usuário, é gravado em arquivo e tem o SHA-256 conferido antes de abrir o instalador oficial do Android. A instalação exige confirmação do usuário e, conforme a versão do Android, autorização para instalar aplicativos desta fonte.

O manifesto de versão fica em `latest.json`. Para liberar uma atualização, é necessário publicar um APK de release com o mesmo identificador de pacote e a mesma chave de assinatura das versões anteriores, atualizar `versionCode`, `versionName`, URL e SHA-256 no manifesto. O APK de teste da CI usa o pacote `.preview` e assinatura de depuração; ele não é uma atualização da instalação de produção.

A chave de release foi gerada fora do repositório e deve ser guardada pelo responsável pelo projeto. O pacote de configuração contém o keystore e os valores necessários para cadastrar, manualmente, estes GitHub Actions secrets: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` e `ANDROID_KEY_PASSWORD`. Nunca faça commit do keystore ou das senhas.

O workflow `.github/workflows/release.yml` publica versões assinadas quando uma tag `v*` é enviada. Ele anexa o APK universal e o manifesto `latest.json`, com SHA-256. O atualizador consulta esse manifesto na release mais recente. O pacote `.preview` não exibe o banner de atualização, pois ele é destinado a teste lado a lado e não deve instalar o pacote de produção por engano.

Antes de criar uma tag de release, atualize `version` em `pubspec.yaml` com um `build number` maior que o da versão instalada (por exemplo, `1.0.3+4`) e envie uma tag correspondente (`v1.0.3`). Cadastre os quatro secrets de assinatura no GitHub antes de publicar.

Sem cadastrar os secrets, a publicação de release falhará intencionalmente. O APK de teste da CI é ARM64 e usa assinatura de depuração, para validar no telefone de teste com tamanho menor. A release de produção é compilada como APK universal. Para não sobrescrever nem desinstalar a instalação antiga sem conhecer sua assinatura, o novo pacote de release usa o identificador `com.mundoplaytv.next`; a prévia usa `com.mundoplaytv.next.preview`. Assim, o app antigo `com.mundoplaytv` permanece instalado. O banco SQLite não é migrado automaticamente entre identificadores diferentes, então será necessário importar a playlist novamente no novo app. O teste real de instalação/atualização em celular e Android TV ainda é necessário.

## Pendências conhecidas

- Integração completa de EPG/XMLTV.
- Mini-player.
- Controles de seleção de áudio e legendas.
- Contagem regressiva antes do próximo episódio.
- Ferramentas de pular abertura e histórico local desses pontos.
- Estratégia de fallback entre mecanismos de reprodução, caso testes reais demonstrem necessidade.
- Revisão e consolidação de arquivos legados/duplicados.
- Testes de integração e carga com playlists reais e grandes.
- Medição de memória, tempo de importação, pesquisa e navegação em dispositivos reais.

## Verificações antes de uma versão de produção

1. Executar formatação, análise estática e testes automatizados.
2. Gerar e instalar o APK de teste.
3. Importar uma playlist real autorizada no aparelho.
4. Verificar interrupção/reinício da importação, troca de catálogo e persistência dos dados.
5. Medir memória e responsividade durante importação e navegação.
6. Testar reprodução de canais, filmes e episódios em celular e Android TV.

## Assinatura Android

O APK de prévia da CI usa o sufixo de pacote `.preview` e assinatura de depuração. Ele é destinado a testes lado a lado e não substitui uma instalação de produção assinada com a chave original.

