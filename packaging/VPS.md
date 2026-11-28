# VPS — Store e imagens ArchyOS

Servidor: Oracle ARM (aarch64), Arch Linux ARM, usuário `lazaro`, web root
`~/archy-store-server`. A Store escuta na porta `8090` e publica somente:

- `/catalog.json`
- `/catalog.json.sha256`
- `/packages/<id>.tar.gz`
- `/updates/ui/ui-update.json`
- `/updates/ui/ui-update-<version>.tar.gz` (canal **ArchyOS UI**)

Qualquer outro caminho responde `404` (sem directory listing, sem CORS `*`).
As imagens `.img.xz` ficam em `~/archy-store-server/current/images/` para
`scp`/nginx separado; **o servidor da Store não serve `/images`**.

## 1. Preparação única

Na VPS, dentro de `~/ArchyOS`:

```bash
sudo pacman -Syu --noconfirm rsync curl xz git python python-pyside6
mkdir -p ~/archy-store-server/{releases,logs}
install -m 644 packaging/archy-store.service ~/.config/systemd/user/archy-store.service
loginctl enable-linger "$USER"
systemctl --user daemon-reload
systemctl --user enable --now archy-store.service
systemctl --user status archy-store.service --no-pager
```

Firewall (UFW):

```bash
sudo ufw allow 8090/tcp comment 'ArchyOS Store'
sudo ufw enable
sudo ufw status verbose
```

Alternativa com `iptables`:

```bash
sudo iptables -I INPUT -p tcp --dport 8090 -j ACCEPT
```

## 2. Publicar catálogo e 70 pacotes

```bash
cd ~/ArchyOS
SOURCE_DATE_EPOCH="$(git log -1 --format=%ct)" bash packaging/deploy-store.sh
```

O script gera os pacotes, valida `catalog.json.sha256`, copia para
`releases/store-<timestamp>-<git>`, troca `current` por symlink atômico,
reinicia o serviço e faz health check:

```bash
curl -fsS http://127.0.0.1:8090/catalog.json \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); print(len(d), "apps"); assert len(d)==70'
journalctl --user -u archy-store.service -n 50 --no-pager
tail -n 50 ~/archy-store-server/logs/server.log
curl -fsS http://127.0.0.1:8090/catalog.json.sha256
```

### ArchyOS UI e ArchyOS Update

```bash
cd ~/ArchyOS
SOURCE_DATE_EPOCH=1700000000 bash scripts/build-ui-update.sh
bash packaging/deploy-ui-update.sh
curl -fsS http://127.0.0.1:8090/updates/ui/ui-update.json
```

`deploy-ui-update.sh` gera o bundle determinístico, chama
`packaging/deploy-store.sh` com `SKIP_BUILD=1` (staging + symlink atômico) e faz
health check do manifesto. O bundle atual tem ~200 KB e contém apenas
`Main.qml`, `apps/`, `ui/`, `backend/`, arquivos selecionados de `store/`,
`packaging/release-config.json` e `README.md`. `uiUpdateVersion` no config é a
versão instalada na imagem; `uiUpdateReleaseVersion` é a versão publicada.

Na interface, **ArchyOS Update** verifica os dois canais e baixa o que existir,
começando pelo **ArchyOS UI**. **ArchyOS System** é a imagem completa e só é
baixada quando há versão nova. Nada é aplicado sem confirmação explícita, e os
dois canais têm rollback.

O catálogo publicado usa manifesto v2: `manifestVersion`, `version`,
`permissions`, `dependencies`, `changelog`, `minOsVersion` e `capabilities`,
além de `sha256`/`bytes` por pacote. O `deploy-store.sh` valida o `.sha256` do
catálogo e o hash/tamanho de todos os 70 pacotes **antes** de trocar `current`.
O catálogo usa dedupe obrigatório: `feeds` (duplicata de `rss`) e
`podcast-player` (duplicata de `podcasts`) foram removidos, junto com seus
`.tar.gz`. Os sete apps novos com manifesto v2 são `mail`, `browser`,
`stopwatch`, `hashgen`, `taxcalc`, `pacman` e `torrent`; `ARCHYOS_EXPECTED_PACKAGES`
permite ajustar a contagem esperada (padrão `70`).
As capabilities são `files.read`, `files.write`, `network.http`,
`vault.secrets`, `vault.totp`, `terminal.spawn`, `media.playback`,
`camera.capture`, `system.packages` e `store.catalog`; a tabela completa está em
`docs/ARCHITECTURE.md`.

## 3. Publicar uma imagem

Na máquina de build (ou na própria VPS), gere e valide primeiro:

```bash
BASE_IMAGE_URL='https://os.archlinuxarm.org/os/ArchLinuxARM-rpi-aarch64-2026-...tar.gz' \
BASE_IMAGE_SHA256='<64 hex>' \
sudo bash build_archyos.sh --size 8G

bash inject_ui.sh
bash scripts/check-release.sh
```

Depois, na VPS:

```bash
cd ~/ArchyOS
ARCHYOS_IMAGE="$PWD/ArchyOS-1.1.0.img.xz" bash packaging/deploy-image.sh
curl -fsSI http://127.0.0.1:8090/catalog.json | head
ls -l ~/archy-store-server/current/images/
```

Para oferecer download HTTP das imagens, use um nginx separado apontando para
`~/archy-store-server/current/images/`; não altere o allowlist do `server.py`.

### Safe Mode e atualizador A/B na imagem

A imagem instalada contém:

```
/usr/local/bin/archyos-safe-mode
/usr/local/bin/archyos-system-update
/usr/local/bin/archyos-ui-update
/usr/local/bin/archyos-calibrate-touch
/usr/local/bin/archyos-set-brightness
/usr/local/bin/archyos-hardware-selftest
```

`archyos-safe-mode enable` cria `/boot/archyos-safe` e reinicia; `disable`
remove o marcador e reinicia; `status` apenas imprime o estado.
`archyos-system-update prepare <manifest.json>` valida `version`, `released`,
`sha256` (64 hex), `size` (positivo), `url` (`https://`, sem credenciais) e
`changelog`, baixa o `.img.xz` com `curl --retry 3`, confere o hash e grava no
slot inativo (`/var/lib/archyos/update/slots/{a,b}`). `commit` troca `current` e
`previous` com symlink atômico e reescreve `/etc/archyos-release`; `rollback`
volta ao slot anterior. O estado fica em `.../update/state.json` para
`sys.updateState`/`sys.updateInfo`.

O build gera `<imagem>.update.json` com os campos exigidos pelo updater. Antes
de publicar, edite o campo `url` (ou defina `ARCHYOS_UPDATE_URL` no build) e
valide junto com a release:

```
ARCHYOS_UPDATE_MANIFEST="$PWD/ArchyOS-1.1.0.img.xz.update.json" \
  bash scripts/check-release.sh
```

## 4. Rollback

Cada deploy grava `previous` antes de trocar `current`:

```bash
ROOT=~/archy-store-server
readlink -f "$ROOT/current"
readlink -f "$ROOT/previous"

TARGET="$(readlink -f "$ROOT/previous")"
[ -n "$TARGET" ] && [ -d "$TARGET" ] || { echo 'sem release anterior'; exit 1; }
ln -sfn "$TARGET" "$ROOT/current.tmp-rollback"
mv -Tf "$ROOT/current.tmp-rollback" "$ROOT/current"
systemctl --user restart archy-store.service
curl -fsS http://127.0.0.1:8090/catalog.json >/dev/null && echo rollback OK
```

As releases antigas são limitadas a `ARCHYOS_KEEP_RELEASES` (padrão `3`); a
apontada por `previous` nunca é removida automaticamente.

## 5. Variáveis da Store

| Variável | Uso | Padrão no serviço |
| --- | --- | --- |
| `ARCHY_STORE_BIND` | endereço de escuta | `0.0.0.0` |
| `ARCHY_STORE_PORT` | porta | `8090` |
| `ARCHY_STORE_ROOT` | web root | `~/archy-store-server/current` |
| `ARCHY_STORE_CORS_ORIGIN` | origens exatas, separadas por vírgula | vazio (sem CORS) |
| `ARCHY_STORE_LOG` | log rotativo (1 MiB × 3) | `~/archy-store-server/logs/server.log` |
| `ARCHY_STORE_DEPLOY_ROOT` | raiz dos releases nos scripts | `~/archy-store-server` |
| `ARCHYOS_KEEP_RELEASES` | retenção de releases | `3` |

Para liberar CORS para origens específicas, use um drop-in (nunca `*`):

```bash
mkdir -p ~/.config/systemd/user/archy-store.service.d
cat > ~/.config/systemd/user/archy-store.service.d/cors.conf <<'EOF'
[Service]
Environment=ARCHY_STORE_CORS_ORIGIN=https://app.example,http://localhost:8090
EOF
systemctl --user daemon-reload
systemctl --user restart archy-store.service
```

## 6. Chave cloud

Distribuição não embute chave privada. Para uso pessoal (não redistribuir):

```bash
ARCHYOS_EMBED_CLOUD_KEY=1 bash inject_ui.sh
```

O padrão `0` remove `data/cloud/id_ed25519` da imagem e mantém
`cloud_ssh_key` vazio no config de fábrica. O config atual do usuário dentro da
imagem nunca é sobrescrito: apenas chaves faltantes são mescladas.

## 7. Dados de recursos avançados

O build e o injetor criam, sem apagar conteúdo existente:

```
data/trash                 lixeira
data/notes/history         histórico de notas
data/calibration           calibração do toque
data/vault/recovery        códigos de recuperação do cofre
data/vault/backups         backups do cofre
data/vault/previews        prévias de restauração
data/automations           automações
data/alerts                alertas
data/profiles              perfis
data/logs                  logs locais
data/screenshots           capturas de tela
```

Cofre com recuperação/2FA, preview de restauração e retenção, automações,
alertas, perfis e logs são configurados pelo backend; a infraestrutura apenas
garante os diretórios e as permissões (`0755`, `root:root` na imagem).

