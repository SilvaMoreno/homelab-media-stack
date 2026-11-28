# 🎬 Media Server & Servarr Stack (Docker + Traefik + VPN)

Arquitetura completa de automação de mídia com isolamento de VPN para downloads, proxy reverso via **Traefik** e streaming via **Jellyfin**.

---

## 📂 Estrutura de Diretórios (`/data`)

```text
/data
├── books
├── downloads
│   ├── nzbget
│   │   ├── completed
│   │   ├── intermediate
│   │   ├── nzb
│   │   ├── queue
│   │   └── tmp
│   └── qbittorrent
│       ├── completed
│       ├── incomplete
│       └── torrents
├── movies
├── musics
├── shows
└── youtube
```

---

## 📋 Índice de Serviços e Portas Internas

| Serviço | Função | Endereço Local | IP Interno (`servarrnetwork`) | Porta Interna |
| :--- | :--- | :--- | :--- | :--- |
| **Gluetun** | Túnel VPN (Kill Switch) | — | `172.39.0.2` | — |
| **qBittorrent** | Cliente BitTorrent (via VPN) | `http://qbittorrent.media.test` | `172.39.0.2` | `8080` |
| **NZBGet** | Cliente Usenet (via VPN) | `http://nzbget.media.test` | `172.39.0.2` | `6789` |
| **Prowlarr** | Gestor de Indexadores (via VPN) | `http://prowlarr.media.test` | `172.39.0.2` | `9696` |
| **FlareSolverr** | Bypass Cloudflare (via VPN) | `http://flaresolverr.media.test` | `172.39.0.2` | `8191` |
| **Sonarr** | Automação de Séries e Animes | `http://sonarr.media.test` | `172.39.0.3` | `8989` |
| **Radarr** | Automação de Filmes | `http://radarr.media.test` | `172.39.0.4` | `7878` |
| **Lidarr** | Automação de Músicas | `http://lidarr.media.test` | `172.39.0.5` | `8686` |
| **Bazarr** | Legendas Automáticas | `http://bazarr.media.test` | `172.39.0.6` | `6767` |
| **Seerr** | Portal de Pedidos | `http://seerr.media.test` | `172.39.0.7` | `5055` |
| **Jellyfin** | Servidor de Streaming | `http://jellyfin.media.test` | `172.39.0.8` | `8096` |

---

## 🚀 Passo 0: Preparação do Ambiente

### 1. Criar a Estrutura de Pastas e Permissões
```bash
sudo mkdir -p /data/{books,movies,musics,shows,youtube} \
  /data/downloads/nzbget/{completed,intermediate,nzb,queue,tmp} \
  /data/downloads/qbittorrent/{completed,incomplete,torrents}

sudo chown -R 1000:1000 /data
```

### 2. Rede Externa do Traefik Local & Arranque
```bash
docker network create servarr_traefik_local
docker compose up -d
```

### 3. Domínios Locais (`/etc/hosts`)
Adicione a seguinte linha ao ficheiro `/etc/hosts` da máquina onde abre o navegador:

```text
127.0.0.1 jellyfin.media.test seerr.media.test sonarr.media.test radarr.media.test lidarr.media.test bazarr.media.test prowlarr.media.test qbittorrent.media.test nzbget.media.test flaresolverr.media.test
```

---

## ⚙️ Ordem de Configuração Manual

> **Importante:** Siga exatamente a ordem abaixo para garantir que todas as chaves de API e caminhos de pastas funcionem sem erros.

### Passo 1: Clientes de Download (`qBittorrent` e `NZBGet`)

#### A. qBittorrent (`http://media.test`)
1. Obtenha a palavra-passe temporária:
   ```bash
   docker logs qbittorrent 2>&1 | grep "temporary password"
   ```
2. Faça login com `admin` e a senha obtida.
3. Vá a **Tools (Engrenagem) > Options**:
   - **Web UI**: Defina uma palavra-passe fixa e guarde.
   - **Downloads**:
     - *Default Save Path*: `/data/downloads/qbittorrent/completed`
     - Ative *Keep incomplete torrents in*: `/data/downloads/qbittorrent/incomplete`
     - Ative *Copy .torrent files to*: `/data/downloads/qbittorrent/torrents`
   - **BitTorrent**: Desative *Anonymous Mode* (necessário para trackers privados).

#### B. NZBGet (`http://media.test`)
1. Faça login com `nzbget` / `tegbzn6789` (altere a senha em **Settings > Security**).
2. Vá a **Settings > Paths** e configure:
   - **MainDir**: `/data/downloads/nzbget`
   - **DestDir**: `${MainDir}/completed`
   - **InterDir**: `${MainDir}/intermediate`
   - **NzbDir**: `${MainDir}/nzb`
   - **QueueDir**: `${MainDir}/queue`
   - **TempDir**: `${MainDir}/tmp`
3. Clique em **Save all changes** e **Reload NZBGet**.

---

### Passo 2: Gestor de Indexadores (`Prowlarr`)
1. Aceda a `http://media.test` e crie a conta de administrador (**Authentication Method: Forms**).
2. **Ligar o FlareSolverr**:
   - Vá a **Settings > Indexers > + (Add Indexer Proxy) > FlareSolverr**.
   - **Name**: `FlareSolverr`
   - **Host**: `http://172.39.0.2:8191`
   - **Tags**: `flaresolverr`
   - Clique em **Test** e **Save**.
3. **Adicionar Indexadores**:
   - Vá a **Indexers > + Add Indexer**, adicione os trackers desejados (ex: `1337x`, `YTS`, `EZTV`, `Nyaa.si`).
   - Nos indexadores com proteção Cloudflare, preencha o campo **Tags** com `flaresolverr`.
4. **Ligar Clientes de Download**:
   - Vá a **Settings > Download Clients > + > qBittorrent**:
     - **Host**: `172.39.0.2` | **Port**: `8080` | **User/Pass**: os do qBittorrent.
   - *(Opcional)* **+ > NZBGet**:
     - **Host**: `172.39.0.2` | **Port**: `6789` | **User/Pass**: os do NZBGet.

---

### Passo 3: Automação de Mídia (`Sonarr`, `Radarr` e `Lidarr`)
Repita os 4 passos abaixo para cada aplicação:
- **Sonarr**: `http://media.test`
- **Radarr**: `http://media.test`
- **Lidarr**: `http://media.test`

1. **Segurança**: Crie o utilizador e palavra-passe inicial (**Forms**).
2. **Pasta Raiz (Root Folder)**:
   - Vá a **Settings > Media Management > Add Root Folder**:
     - **Sonarr**: `/data/shows`
     - **Radarr**: `/data/movies`
     - **Lidarr**: `/data/musics`
3. **Clientes de Download**:
   - Vá a **Settings > Download Clients > + > qBittorrent**:
     - **Host**: `172.39.0.2` | **Port**: `8080` | **User/Pass**: os do qBittorrent.
     - **Category**: `tv-sonarr` (Sonarr) | `movies-radarr` (Radarr) | `music-lidarr` (Lidarr).
   - *(Opcional)* **+ > NZBGet**:
     - **Host**: `172.39.0.2` | **Port**: `6789` | **User/Pass**: os do NZBGet.
     - **Category**: `Series` (Sonarr) | `Movies` (Radarr) | `Music` (Lidarr).
4. **Copiar API Key**:
   - Vá a **Settings > General** e copie a **API Key** de cada um.

---

### Passo 4: Sincronizar `Prowlarr` com os `*Arr`
1. Volte a `http://media.test` > **Settings > Apps > +**:
   - **Sonarr**:
     - **Prowlarr Server**: `http://172.39.0.2:9696`
     - **Sonarr Server**: `http://172.39.0.3:8989`
     - **API Key**: *(cole a chave do Sonarr)*
   - **Radarr**:
     - **Prowlarr Server**: `http://172.39.0.2:9696`
     - **Radarr Server**: `http://172.39.0.4:7878`
     - **API Key**: *(cole a chave do Radarr)*
   - **Lidarr**:
     - **Prowlarr Server**: `http://172.39.0.2:9696`
     - **Lidarr Server**: `http://172.39.0.5:8686`
     - **API Key**: *(cole a chave do Lidarr)*
2. Clique em **Sync App Indexers** no topo da página para propagar os indexadores.

---

### Passo 5: Legendas Automáticas (`Bazarr`)
1. Aceda a `http://media.test`.
2. **Idiomas**: Vá a **Settings > Languages**, adicione `Portuguese` e `Portuguese (Brazil)`, e crie um **Languages Profile** ativando ambos.
3. **Provedores**: Vá a **Settings > Providers > +** e adicione fontes (ex: `OpenSubtitles.com`, `Podnapisi`).
4. **Ligar ao Sonarr e Radarr**:
   - **Settings > Sonarr**: Ative (`Enabled`), **Address**: `172.39.0.3`, **Port**: `8989`, cole a **API Key do Sonarr**.
   - **Settings > Radarr**: Ative (`Enabled`), **Address**: `172.39.0.4`, **Port**: `7878`, cole a **API Key do Radarr**.

---

### Passo 6: Servidor de Streaming (`Jellyfin`)
1. Aceda a `http://media.test` e conclua o assistente inicial (idioma e conta de administrador).
2. **Adicionar Bibliotecas**:
   - **Filmes (Movies)**: `/data/movies`
   - **Séries (Shows)**: `/data/shows`
   - **Música (Music)**: `/data/musics`
   - **Livros (Books)**: `/data/books`
   - **YouTube / Outros**: `/data/youtube`
3. **Aceleração de Hardware (Intel QuickSync)**:
   - Vá a **Painel de Controlo > Reprodução > Transcodificação**, ative **Intel QuickSync (QSV)** e guarde.

---

### Passo 7: Portal de Pedidos (`Seerr`)
1. Aceda a `http://media.test` e selecione **Sign in with Jellyfin**:
   - **Jellyfin URL**: `http://172.39.0.8:8096`
   - Entre com as credenciais do administrador do Jellyfin e sincronize as bibliotecas.
2. **Ligar Radarr e Sonarr**:
   - **Radarr**: Host `172.39.0.4` | Porta `7878` | API Key | Root Folder `/data/movies` | Marcar **Default Server**.
   - **Sonarr**: Host `172.39.0.3` | Porta `8989` | API Key | Root Folder `/data/shows` | Marcar **Default Server**.
3. Correções conforme a causa mais comum
Permissão na pasta ./seerr (Causa mais frequente): A imagem oficial ghcr.io/seerr-team/seerr corre internamente com o utilizador node (1000:1000) e falha ao iniciar se a pasta ./seerr no anfitrião foi criada pelo Docker como root. Corrija as permissões:bash
`sudo chown -R 1000:1000 ./seerr && docker compose restart seerr`
---

## 🌐 Migração para Produção (Servidor)

1. **DNS**: Crie registros `A` ou `CNAME` apontando para o IP do servidor apenas para os subdomínios necessários:
   - **Públicos (Uso diário)**: `://seudominio.com` e `://seudominio.com`
   - **Administração (Opcional - exigir senha forte)**: `sonarr`, `radarr`, `lidarr`, `bazarr`, `prowlarr`, `qbittorrent`
   - **Nunca expor**: `flaresolverr` (uso estritamente interno).
2. **`.env`**: Comente as variáveis locais e descomente as de produção (`DOMAIN`, `TRAEFIK_NETWORK`, `TRAEFIK_ENTRYPOINT`).
3. **`docker-compose.yaml`**: Comente todo o bloco do serviço `traefik:` (pois o servidor já possui um Traefik ativo).
4. Suba a stack com `docker compose up -d`.
