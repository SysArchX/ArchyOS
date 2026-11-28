# ArchyOS — arquitetura

## Fluxo de execução

```
Main.qml
  -> Loader (app.qml de apps/<id>/app.qml ou pacote da Store)
     -> propriedades/contexto `sys` e `theme`
        -> backend/bridge.py (Bridge)
           -> backend/config.py, vault.py, store.py, network.py, ...
              -> arquivos em /opt/archyos/data
              -> serviços do sistema (NetworkManager, PipeWire, systemd, VPS)
                 -> Store HTTP: /catalog.json + /packages/<id>.tar.gz
                  -> ArchyOS UI: /updates/ui/ui-update.json + ui-update-<version>.tar.gz
```

A janela raiz expõe dois contextos QML:

- `sys`: ponte de funcionalidades (`Bridge`). Toda chamada de app passa por ela.
- `theme`: aparência e tokens visuais (`Theme`).

Pacotes hospedados são arquivos `<id>/manifest.json` + `<id>/app.qml` dentro de
`store/packages/<id>.tar.gz`. O catálogo `store/catalog.json` descreve todos os
70 pacotes e inclui manifesto v2 (veja abaixo).

### Catálogo e dedupe

O catálogo é gerado a partir de `store/apps_data.py` com **70 apps** e dedupe
obrigatório por id e por nome. Foram removidas as duplicatas históricas `feeds`
(duplicata de `rss`) e `podcast-player` (duplicata de `podcasts`); seus arquivos
`packages/feeds.tar.gz` e `packages/podcast-player.tar.gz` são apagados na
regeneração. Entradas novas (manifesto v2 completo): `mail`, `browser`,
`stopwatch`, `hashgen`, `taxcalc`, `pacman` e `torrent`. Apps com interface rica
são renderizados por `packaging/store_templates/rich.qml` via `TEMPLATE_FOR_ID`;
`TEMPLATE_FOR_MODE` continua como fallback (`calculator`, `vault`, `draw`,
`data`, `static`). O placeholder `@@KIND@@` recebe o próprio id do app.

## Contrato do `sys`

| Propriedade / método | Tipo | Uso |
| --- | --- | --- |
| `sys.manifestVersion` | int | Versão do contrato de manifesto (`2`). |
| `sys.activeApp` | string | Id do app em primeiro plano, ou `""` na Home. |
| `sys.appManifest(id)` | string/objeto | Manifesto v2 do app hospedado. |
| `sys.appPermission(id, cap)` | bool | Permissão/capability concedida ao app. |
| `sys.featureEnabled(name)` | bool | Feature flag de `packaging/release-config.json`. |
| `sys.onboardingComplete` | bool | Wizard de primeiro uso concluído. |
| `sys.completeOnboarding(json)` | void | Grava as escolhas do wizard no config do usuário. |
| `sys.safeMode` | bool | Sistema iniciado com `/boot/archyos-safe`. |
| `sys.rebootSafeMode()` | void | Alterna o marcador de Safe Mode e reinicia. |
| `sys.updateState` | string | `idle`, `ready`, `success`, `rollback` ou `unknown`. |
| `sys.updateInfo` | objeto | Release mais nova encontrada pelo `checkSystemUpdate()`. |
| `sys.checkSystemUpdate()` | bool | Busca `systemUpdateManifestUrl` e só preenche `updateInfo` se a versão for mais nova que a imagem. |
| `sys.prepareSystemUpdate(json)` | void | Chama `archyos-system-update prepare` com a URL do manifest. |
| `sys.applySystemUpdate()` | void | Chama `archyos-system-update commit`. |
| `sys.rollbackSystemUpdate()` | void | Chama `archyos-system-update rollback`. |
| `sys.uiUpdateState` | string | Estado do canal **ArchyOS UI**: `idle`, `available`, `ready`, `applying`, `success` ou `failed`. |
| `sys.uiUpdateInfo` | objeto | Manifesto do patch (`version`, `sha256`, `size`, `url`, `changelog`, `baseVersion`). |
| `sys.uiUpdateAvailable` | bool | Versão do patch mais nova que `uiUpdateVersion`. |
| `sys.uiUpdateSlots` | objeto | Slots A/B do canal de UI (`current`, `previous`). |
| `sys.uiUpdateError` | string | Último erro do canal de UI. |
| `sys.checkUiUpdate()` | bool | Busca `uiUpdateManifestUrl` e atualiza `uiUpdateInfo`. |
| `sys.prepareUiUpdate(json)` | bool | Baixa/valida o bundle e grava no slot inativo. |
| `sys.applyUiUpdate()` | bool | Aplica o slot preparado; nunca automático. |
| `sys.rollbackUiUpdate()` | bool | Volta ao slot anterior. |

`python main.py --skip-onboarding` define `ARCHYOS_SKIP_ONBOARDING=1` e marca
`onboardingComplete` apenas em memória; nada é persistido no config do usuário.
`--selftest` e `--shot` já implicam esse comportamento.

## Manifesto v2

Campos aditivos mantidos em `store/catalog.json` e no `manifest.json` de cada
pacote. Clientes v1 ignoram os campos novos.

| Campo | Descrição |
| --- | --- |
| `manifestVersion` | Sempre `2`. |
| `version` | Versão do app. |
| `permissions` | Conjunto mínimo: `files`, `network`, `vault`, `terminal`, `media`, `camera`, `system`, `store`. |
| `dependencies` | Pacotes Arch necessários (mesmo conteúdo de `pacman`). |
| `changelog` | Texto curto da versão publicada. |
| `minOsVersion` | Versão mínima do ArchyOS. |
| `capabilities` | Capacidades granulares derivadas de `permissions`. |
| `sha256` / `bytes` | Hash e tamanho do `.tar.gz`, validados no deploy. |

### Capabilities

| Capability | Permissão de origem | Uso típico |
| --- | --- | --- |
| `files.read` | `files` | Ler arquivos do usuário. |
| `files.write` | `files` | Salvar notas, desenhos e capturas. |
| `network.http` | `network` | Consultas HTTP e feeds. |
| `vault.secrets` | `vault` | Ler o cofre local. |
| `vault.totp` | `vault` | Gerar códigos TOTP. |
| `terminal.spawn` | `terminal` | Executar comandos allowlist. |
| `media.playback` | `media` | Reprodução de áudio/vídeo. |
| `camera.capture` | `camera` | Captura com `ffmpeg`/`ffplay`. |
| `system.packages` | `system` | Gerenciamento de pacotes via backend. |
| `store.catalog` | `store` | Consulta ao catálogo pela Store. |

## Feature flags

`packaging/release-config.json` contém:

| Flag | Padrão | Finalidade |
| --- | --- | --- |
| `enableCloud` | `true` | Backup/cloud. |
| `enableStoreUpdates` | `true` | **ArchyOS System** (imagem completa) pela Store. |
| `enableUiUpdates` | `true` | **ArchyOS UI** (QML/backend/config, poucos MB). |
| `enableWidgets` | `true` | Widgets e Spotlight. |
| `enableSafeMode` | `true` | Entrada/saída do Safe Mode. |
| `enableOnboarding` | `true` | Wizard de primeiro uso. |
| `enableEcoMode` | `true` | Perfil econômico. |
| `enableExternalApps` | `false` | Apps externos (desligado por padrão). |
| `enableTelemetry` | `false` | Telemetria (desligada por padrão). |

`penButtonGpio` é uma chave opcional separada: `null` (padrão) significa caneta
passiva sem botão; um número de pino só deve ser usado se houver botão externo
via GPIO. O merge feito por `inject_ui.sh` adiciona chaves ausentes, mas nunca
sobrescreve valores escolhidos pelo usuário.

## Safe Mode e A/B

- `/usr/local/bin/archyos-safe-mode enable|disable|status|toggle` controla
  `/boot/archyos-safe`. `sys.rebootSafeMode()` usa `toggle`.
- `/usr/local/bin/archyos-system-update prepare|commit|rollback|status` usa
  `/var/lib/archyos/update/slots/{a,b}`, com `current` e `previous` trocados por
  symlink atômico. O estado é exposto em `state.json`.
- `prepare` aceita um JSON local ou HTTPS, valida `version`, `released`,
  `sha256`, `size`, `url`, `changelog`, baixa com `curl` e verifica o hash antes
  de gravar o slot inativo.
- `/usr/local/bin/archyos-ui-update prepare|commit|rollback|status` é o canal
  **ArchyOS UI**. Usa `/var/lib/archyos/ui-update/slots/{a,b}` e links
  `current`/`previous` próprios. `prepare` rejeita qualquer arquivo fora da
  allowlist (`Main.qml`, `apps/`, `ui/`, `backend/`, `store/apps_data.py`,
  `store/build_packages.py`, `store/server.py`,
  `packaging/release-config.json`, `README.md`) e nunca toca `data/config.json`,
  notas, cofre ou lixeira.
- `scripts/build-ui-update.sh` gera o bundle determinístico e
  `store/updates/ui/ui-update.json`. `uiUpdateVersion` é a versão instalada na
  imagem; `uiUpdateReleaseVersion` é a versão publicada pelo bundle. Assim o
  patch recém-publicado aparece como disponível no primeiro boot.
- **ArchyOS Update** é o único painel de atualização: `updateAll()` chama
  `checkSystemUpdate()` e `checkUiUpdate()` e baixa o que estiver disponível em
  cada canal (UI primeiro, System só se houver imagem mais nova). Os cards
  separados foram removidos; download e aplicação continuam com confirmações
  distintas, e `rollbackAll()` desfaz os canais aplicados.

## Diretórios de dados criados no first boot

```
data/trash                 lixeira
data/notes/history         histórico de notas
data/calibration           matriz/arquivo de calibração do toque
data/vault/recovery        códigos de recuperação do cofre
data/vault/backups         backups criptografados do cofre
data/vault/previews        prévias de restauração (não persistem segredos)
data/automations           rotinas/automações
data/alerts                regras e histórico de alertas
data/profiles              perfis de energia/usuário
data/logs                  logs locais do shell
data/screenshots           capturas geradas por --shot
```

## Barra, gestos e fullscreen

- A barra inferior volta à Home com um toque; swipe curto para cima também volta
  à Home, e pressão longa abre o seletor de apps.
- Com a barra/fullscreen habilitado, **duplo toque no topo** retorna à Home sem
  sair do app. O app pode pedir fullscreen (`window.fullscreen = true` no QML)
  desde que não esteja no Safe Mode.
- A borda superior esquerda abre a Central de Notificações; a direita abre a
  Central de Controle.

### Caneta passiva (XPT2046)

O painel TFT 3.5" é **resistivo XPT2046**; a caneta é passiva e **não tem
botão**. Canetas com botão são capacitivas e não funcionam nesse painel.

| Gesto com caneta passiva | Ação |
| --- | --- |
| Toque duplo | Voltar; em fullscreen, voltar à Home. |
| Toque longo | Menu de contexto. |
| Arrastar | Desenhar ou selecionar, conforme o app. |
| Swipe da borda esquerda | Voltar. |

`penButtonGpio` em `packaging/release-config.json` é **opcional**, padrão
`null` (desligado). Somente configure com um número de pino se o hardware
tiver um botão externo ligado à GPIO; o firmware não depende de botão na
caneta.
