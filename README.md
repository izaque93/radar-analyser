# Radar Analyser

Aplicativo Flutter para receber, decodificar e visualizar dados ASTERIX de radar
em um mapa, com suporte a fluxo UDP, reprodução de arquivos e gravação PCAP.

## Recursos

- Recepção de datagramas UDP unicast ou multicast, escolhendo a interface de
  rede, o endereço multicast e a porta local.
- Decodificação e visualização de CAT034 (sensores), CAT048 (pistas e plots) e
  CAT008 (vetores meteorológicos).
- Detalhes de sensores e aeronaves, seleção e acompanhamento de pistas no mapa,
  histórico de potência SSR/PSR e indicadores CAT048.
- Filtros combináveis por Código A, nível de voo e classe de detecção PSR/SSR.
- Gravação de datagramas UDP IPv4 em arquivos PCAP e reprodução de PCAP ou de
  blocos ASTERIX.
- Mapas online e tiles locais offline no esquema XYZ.
- Diagramas de visibilidade por nível de voo ou ângulo de elevação, calculados
  com tiles de relevo SRTM HGT e combináveis entre radares.
- Persistência local de posições de sensores e configuração do mapa.

## Requisitos

- Flutter e Dart compatíveis com a restrição de SDK declarada em `pubspec.yaml`.
- Windows para executar ou compilar a aplicação Windows.
- Uma rede com tráfego ASTERIX/UDP para visualizar dados ao vivo. O Firewall do
  Windows também precisa permitir o tráfego para o executável usado (Debug e
  Release podem exigir regras diferentes).

## Executar

Na raiz do projeto:

```powershell
flutter pub get
flutter run -d windows
```

Para verificar dispositivos Flutter disponíveis:

```powershell
flutter devices
```

## Versão web

A versão web permite abrir arquivos locais ASTERIX ou PCAP e reproduzi-los no
navegador. O arquivo é lido localmente e não é enviado a um servidor. Posições
dos radares e preferências são armazenadas no navegador.

Navegadores não permitem que esta aplicação escute datagramas UDP diretamente
nem grave PCAP da rede; use a versão desktop para recepção UDP, multicast e
gravação ao vivo. Tiles offline de pastas locais também não estão disponíveis
na web.

Para executar localmente:

```powershell
flutter run -d chrome
```

O deploy é feito pelo GitHub Actions em
`https://izaque93.github.io/radar-analyser/`, após habilitar **Settings >
Pages > Build and deployment > Source: GitHub Actions** no repositório.

## Testes e análise

```powershell
flutter test
flutter analyze
```

Para gerar o executável Windows:

```powershell
flutter build windows --release
```

## Uso básico

1. Abra o aplicativo e escolha a interface de rede; selecione **Todas as
   interfaces** se o fluxo não estiver limitado a uma interface específica.
2. Em **Fluxo de Rede (UDP)**, escolha **UDP Local** ou **Multicast**. Informe a
   porta de destino local (padrão `20110`) e, no modo multicast, o IP do grupo
   (padrão `239.192.0.1`).
3. Inicie a escuta. Para gravar a entrada, clique em **Gravar dados recebidos**,
   escolha o caminho e pare a gravação quando terminar. O arquivo é salvo com a
   extensão `.pcap`.
4. Use **Abrir Arquivo ASTERIX** para reproduzir uma captura PCAP ou um arquivo
   de blocos ASTERIX. A reprodução oferece pausa, velocidade e navegação pela
   gravação.
5. Selecione uma pista ou sensor no mapa para abrir seus detalhes. O botão de
   filtros permite combinar critérios; todos os critérios ativados devem
   corresponder à pista.

O Código A é comparado como valor octal exato. A altitude é filtrada em níveis
de voo (FL); pistas sem altitude reportada não correspondem a um filtro de
altitude ativo. Os horários exibidos são derivados do Time of Day fornecido nas
mensagens, com tratamento da passagem pela meia-noite.

## Diagrama de visibilidade

Abra os detalhes de um radar e escolha **Diagrama de visibilidade**, ou use o
botão de visibilidade ao lado dos filtros no mapa. A análise pode usar um radar
ou combinar vários; cada pixel é colorido conforme a quantidade de radares que
tem linha de visada até a área: azul-claro para um, azul-escuro para dois,
amarelo para três e cores adicionais para mais radares.

Importe tiles SRTM `.hgt` de 1° × 1° do produto
[SRTMGL3 V003 no NASA Earthdata](https://search.earthdata.nasa.gov/search?q=SRTMGL3)
e extraia-os dos arquivos compactados. Não use `SRTMGL3_NUMNC`: esse produto
contém identificadores da origem dos pixels, não as elevações. O cálculo exige
cobertura de relevo sobre os sensores e toda a área analisada; células sem
elevação disponível não são marcadas como visíveis. Os arquivos HGT precisam
ser selecionados novamente quando o aplicativo for reiniciado.

O modo FL trata cada nível como 100 pés de altitude padrão referidos ao nível
médio do mar. No modo ângulo, o valor representa a elevação da linha de visada
em relação ao horizonte local. A altura da antena acima do terreno é ajustável
por radar e começa em 0 m. O cálculo considera curvatura terrestre com raio
efetivo de 4/3, amostragem de terreno de até 90 m, azimutes de 0,25° e resolução
visual de até 2048 pixels no lado maior. Ao detectar obstrução na radial para o
nível ou ângulo escolhido, toda a cobertura além dela permanece bloqueada. É uma
estimativa geométrica e não substitui uma análise de engenharia de propagação.

## Mapas offline

O aplicativo não baixa tiles. Para usar um mapa offline, selecione a pasta-raiz
dos tiles na interface. Os arquivos devem estar organizados em XYZ:

```text
<pasta>/<zoom>/<x>/<y>.png
```

Use um conjunto de tiles obtido de dados locais ou de um provedor que autorize
explicitamente o uso offline. O servidor público `tile.openstreetmap.org` não
permite downloads em lote nem pré-carregamento para uso offline; respeite os
termos de uso e atribuição do provedor escolhido. Sem uma pasta offline
configurada, o mapa usa tiles online do OpenStreetMap.

## Organização do código

O projeto segue uma separação inspirada em MVC:

```text
lib/
  controllers/  estado e processamento das mensagens recebidas
  models/       sensores, pistas, plots, vetores e filtros
  services/     recepção UDP, decodificação ASTERIX, PCAP e preferências
  utils/        conversões geográficas e orientação de ícones
  views/        tela principal, mapa e componentes de interface
test/           testes unitários e de widgets
```

- `RadarController` mantém o estado do radar e aplica os registros decodificados
  aos modelos.
- `AsterixDecoder`, `AsterixUdpReceiver`, `AsterixFilePlayer` e `PcapRecorder`
  isolam a entrada, interpretação e gravação dos dados.
- `AsterixRadarWindowsApp` coordena a interface e as ações do usuário; os
  widgets especializados apresentam o mapa, filtros e detalhes.
- `VisibilityCalculator` calcula cobertura por radial, usa amostragem de relevo
  em HGT e aplica sombria persistente a partir da primeira obstrução.

## Preferências locais

As posições dos sensores e a configuração do mapa são guardadas em
`radar_preferences.json` no diretório de execução. Esse arquivo contém dados
locais da máquina, é ignorado pelo Git e não deve ser compartilhado como parte
do projeto.

O site publicado no GitHub Pages contém apenas o aplicativo web compilado.
Posições reais de sensores, preferências pessoais, arquivos PCAP, dados ASTERIX
recebidos e tiles HGT não são publicados ou distribuídos pelo repositório.
