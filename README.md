# lab.m3d.pro

Laboratório de soro antiofídico e doenças tropicais em rede. Duas ferramentas
web, sem backend e sem banco de dados: tudo o que o usuário digita fica no
navegador dele, em armazenamento local.

Produção: **https://lab.m3d.pro** · versão em [`VERSION`](VERSION) · histórico em [`CHANGELOG.md`](CHANGELOG.md)

## Instalar no servidor

Um comando, do zero ao site no ar com HTTPS:

```bash
curl -fsSL https://raw.githubusercontent.com/LACibermedicina/lab/main/deploy/bootstrap.sh | sudo bash
```

Com opções:

```bash
curl -fsSL https://raw.githubusercontent.com/LACibermedicina/lab/main/deploy/bootstrap.sh \
  | sudo bash -s -- --email voce@m3d.pro --senha equipe:umaSenhaBoa
```

O instalador se vira sozinho:

1. instala o que faltar — Python 3, git, nginx, curl, apache2-utils;
2. acha uma porta TCP livre a partir de **8099**, testando bind de verdade;
3. cria o usuário de serviço `labm3d`, sem shell e sem home;
4. clona este repositório em `/opt/lab-m3d` e sobe o serviço `lab-m3d` no
   systemd, escutando só em `127.0.0.1`, com reinício automático;
5. escreve o vhost do nginx para **lab.m3d.pro** e recarrega;
6. libera 80 e 443 no `ufw`, se estiver ativo;
7. confere se o domínio resolve para este servidor;
8. se resolver, instala o certbot e emite o certificado, com redirecionamento
   para HTTPS e renovação automática;
9. testa o servidor interno e o caminho pelo nginx, e imprime a URL final.

É idempotente: pode rodar de novo quantas vezes quiser.

### Antes, aponte o DNS

No painel do `m3d.pro`:

| Tipo | Nome | Valor          | TTL |
| ---- | ---- | -------------- | --- |
| A    | lab  | 159.223.22.82  | 300 |

Se rodar antes disso, o instalador deixa tudo pronto, avisa que o TLS ficou
pendente e basta repetir o comando depois que o DNS propagar.

### Opções do instalador

| Opção | Efeito |
| --- | --- |
| `--email E` | e-mail para avisos de expiração do certificado |
| `--porta N` | fixa a porta interna, N > 1000 |
| `--dominio D` | outro subdomínio |
| `--ref NOME` | instala uma branch ou tag em vez de `main` |
| `--senha U:S` | protege o site com autenticação básica |
| `--local` | usa os arquivos do checkout atual em vez de clonar |
| `--sem-tls` | só HTTP, por enquanto |
| `--sem-nginx` | sem domínio: serve direto em `http://IP:PORTA` |
| `--com-ip` | faz o nginx responder também pelo IP, enquanto o DNS não aponta |
| `--sem-senha` | remove a autenticação básica |

Com nginx na frente, o serviço escuta só em `127.0.0.1` — a porta interna não
é alcançável de fora, e o vhost responde apenas pelo nome do domínio. Enquanto
o DNS não apontar, use `--com-ip` para abrir pelo endereço numérico, ou crie a
conta direto pelo terminal com `--criar-admin`.


## Visitante, membro e administrador

O site tem três níveis de acesso:

| Nível | Como entra | O que vê |
| --- | --- | --- |
| **Visitante** | sem conta, direto | apresentação, epidemiologia, rede proposta e mapeamento territorial |
| **Membro** | conta aprovada | tudo isso mais o modo de administração: custos, participantes, previsões, captação e painel do gestor |
| **Administrador** | conta com perfil de admin | tudo, mais a aprovação de novos cadastros em `/admin.html` |

### Primeiro acesso, sem senha

Servidor recém-instalado não tem conta nenhuma e entra em **modo de instalação**.
Nesse estado, `/entrar.html`, `/cadastro.html` e `/admin.html` levam todos para
`/inicio.html`, onde o acesso é liberado em duas etapas:

1. **Entrar sem senha** — um clique abre uma sessão provisória de administrador.
2. **Criar a conta** — nome, e-mail e senha. A conta nasce como admin, a sessão
   provisória vira a conta real e o modo de instalação fecha para sempre.

```
https://lab.m3d.pro/inicio.html
```

Enquanto não houver conta, quem chegar a esse endereço consegue abrir a mesma
porta. Faça isso logo depois de instalar, antes de divulgar o endereço. Se
preferir fechar antes mesmo de abrir o navegador, crie a conta pelo terminal:

```bash
sudo python3 /opt/lab-m3d/serve.py --criar-admin
```

Sem argumentos ele pergunta e-mail e senha no terminal, com a senha oculta.
Dá para passar direto: `--criar-admin voce@m3d.pro suaSenhaLonga`. Sem a senha,
uma é gerada e mostrada uma única vez. Esse mesmo comando recupera o acesso se
a senha do admin se perder.

### Não consigo entrar

Um comando resolve, e diz por onde entrar:

```bash
sudo bash /opt/lab-m3d/deploy/acesso.sh
```

Ele atualiza, reaplica a configuração inteira, abre o acesso pelo IP enquanto
o DNS não aponta, confere que o servidor responde e imprime o endereço exato.
Se a autenticação básica do nginx estiver ligada, ele avisa — essa senha é
pedida pelo navegador **antes** de a página carregar, e é uma causa comum de
"não consigo entrar".

Para criar o administrador sem abrir navegador nenhum:

```bash
sudo bash /opt/lab-m3d/deploy/acesso.sh --criar-admin seu@email
```

### Diagnóstico

Se o login não funcionar, rode no servidor:

```bash
sudo python3 /opt/lab-m3d/serve.py --diagnostico
sudo python3 /opt/lab-m3d/serve.py --listar
curl -s localhost:PORTA/api/estado
```

O diagnóstico confere a pasta servida, se o diretório de estado é gravável, se
as páginas de acesso existem, quantas contas há e se sobrou algum administrador
ativo.

**Erro mais comum:** o servidor está rodando uma versão anterior, sem o módulo
de contas, e `/api/entrar` responde 404. As telas de acesso detectam isso e
dizem o que fazer. A correção é:

```bash
sudo bash /opt/lab-m3d/deploy/atualizar.sh
```

### Como funciona o cadastro

Quem pede acesso em `/cadastro.html` entra como **pendente** e não consegue
entrar até um administrador aprovar em `/admin.html`. O administrador aprova,
recusa, remove e pode promover alguém a admin.

### O que é guardado, e onde

Em `/var/lib/lab-m3d/membros.json`, com permissão `0600` e dono do serviço:
nome, e-mail, organização, o papel que a pessoa descreveu e o resumo da senha.
A senha em si não é armazenada — é um PBKDF2-HMAC-SHA256 com sal próprio e
240 mil iterações. A chave que assina os cookies fica em
`/var/lib/lab-m3d/segredo`, criada na primeira execução.

A sessão é um cookie assinado com HMAC, `HttpOnly`, `SameSite=Lax`, válido por
12 horas, e marcado `Secure` quando há HTTPS. Três falhas de senha em cinco
minutos bloqueiam o IP por mais cinco.

### Uma honestidade sobre o limite disso

A conta de membro é verificada no servidor, e a aprovação de cadastros também.
Mas esconder o modo de administração dentro das ferramentas é separação de
interface, não barreira de segurança: um visitante com conhecimento técnico
consegue reexibir aqueles botões no próprio navegador.

Isso não expõe dado de ninguém, porque **o conteúdo que cada pessoa digita nas
ferramentas fica no navegador dela**, não no servidor. Não há nada guardado ali
para vazar. O que o servidor protege de verdade é o cadastro de membros e a
aprovação de acesso.

Se o conteúdo do projeto não puder ser visto por estranhos nem como leitura,
some a isso a autenticação do nginx na instalação:

```bash
curl -fsSL https://raw.githubusercontent.com/LACibermedicina/lab/main/deploy/bootstrap.sh \
  | sudo bash -s -- --senha equipe:umaSenhaBoa
```

Aí o site inteiro passa a exigir senha antes mesmo de carregar.

## Atualizar

Do próprio servidor:

```bash
sudo bash /opt/lab-m3d/deploy/atualizar.sh
```

Ele busca a `main`, reaplica toda a configuração — unit do systemd, nginx,
firewall — preservando porta, domínio e senha, reinicia o serviço e roda o
diagnóstico. Isso importa quando a versão instalada é antiga: o serviço de
antes pode não ter o diretório de estado que o módulo de contas precisa, e só
atualizar os arquivos não bastaria.

Argumentos que não sejam um nome válido de branch são ignorados com aviso, em
vez de virarem um `git fetch` de uma referência inexistente.

**Cole uma linha por vez.** Terminais que juntam linhas coladas transformam dois
comandos em um só. Para encadear, use `&&`:

```bash
sudo bash /opt/lab-m3d/deploy/atualizar.sh && sudo python3 /opt/lab-m3d/serve.py --diagnostico
```

### Publicação automática a cada push

O fluxo em `.github/workflows/deploy.yml` roda o `atualizar.sh` por SSH a cada
push na `main`. Para ativar, configure em *Settings > Secrets and variables >
Actions*:

| Segredo | Valor |
| --- | --- |
| `SSH_HOST` | `159.223.22.82` |
| `SSH_USER` | usuário com permissão de `sudo` |
| `SSH_KEY` | chave privada de deploy, sem senha |
| `SSH_KNOWN_HOSTS` | saída de `ssh-keyscan -H 159.223.22.82` |

Gere a chave só para isso e limite o que ela pode fazer:

```bash
ssh-keygen -t ed25519 -f deploy_key -N "" -C "github-actions lab.m3d.pro"
# no servidor, em ~/.ssh/authorized_keys do usuário de deploy:
command="sudo bash /opt/lab-m3d/deploy/atualizar.sh main",no-port-forwarding,no-agent-forwarding,no-pty ssh-ed25519 AAAA... github-actions
```

Com a diretiva `command=`, a chave só consegue disparar a atualização — nada
mais. E crie o environment `producao` em *Settings > Environments* se quiser
exigir aprovação manual antes de cada publicação.

## Versão

A versão vive em `VERSION`, na raiz, e é lida pelo servidor em tempo de
execução — não há número repetido em outro lugar. Ela aparece no cabeçalho
`Server`, em `GET /api/estado`, no `--diagnostico`, no rodapé da página
inicial e na dica da faixa de sessão, sempre com o commit curto do clone
junto.

```bash
sudo python3 /opt/lab-m3d/serve.py --versao      # 2.2.0+2e87728
curl -s https://lab.m3d.pro/api/estado           # versão, commit e nº de contas
```

Para publicar uma versão nova: suba o número em `VERSION`, descreva em
`CHANGELOG.md`, faça o commit e marque a tag.

```bash
git tag -a v2.3.0 -m "resumo da versão" && git push origin v2.3.0
```

Para instalar uma versão específica no servidor:

```bash
sudo bash /opt/lab-m3d/deploy/atualizar.sh v2.2.0
```

## Operar

```bash
systemctl status lab-m3d        # estado
journalctl -u lab-m3d -f        # logs ao vivo
systemctl restart lab-m3d       # reiniciar
sudo bash /opt/lab-m3d/deploy/desinstalar.sh
```

## Estrutura

```
public/
  index.html        página inicial, com estado da sessão e versão
  inicio.html       primeiro acesso sem senha, só enquanto não há conta
  entrar.html       login ilustrado e animado
  cadastro.html     pedido de acesso como membro
  admin.html        aprovação de cadastros, só para admin
  plataforma.html   Plataforma de Projeto (engajamento, administração, livro PDF)
  territorio.html   Mapeamento territorial em três escalas
  acesso.css        estilo das telas de acesso
  cena.js           ilustração animada do login
  sessao.js         faixa de sessão dentro das ferramentas
serve.py            servidor e cadastro de membros, só biblioteca padrão do Python 3
VERSION             número da versão, fonte única
CHANGELOG.md        histórico de versões
deploy/
  acesso.sh         conserta o acesso e diz por onde entrar
  bootstrap.sh      instalação em um comando, direto do GitHub
  instalar.sh       instalação autoconfigurável
  atualizar.sh      git pull e restart
  desinstalar.sh    remove tudo
```

### Rodar localmente

```bash
python3 serve.py          # http://localhost:8099
LAB_PORT=3000 python3 serve.py
```

## Segurança e dados

- O servidor recebe apenas cadastro e login. Não há upload nem formulário que
  grave conteúdo do projeto.
- O serviço roda sem privilégios, com sistema de arquivos somente leitura,
  limite de 256 MB e listagem de diretório desligada.
- **O site é público por padrão.** Quem tiver o endereço vê tudo, inclusive o
  orçamento e o pipeline de captação que forem preenchidos. Para fechar,
  instale com `--senha usuario:senha`.
- Os dados digitados ficam no navegador de cada pessoa. Nada é transmitido, e
  dois computadores diferentes não veem o mesmo conteúdo.
- Para uso com dado de paciente ou dado pessoal de terceiros, essa arquitetura
  não serve: precisa de servidor com base legal, consentimento e plano de
  proteção de dados aprovados.
- Nunca comite chave privada, `.env` ou credencial neste repositório.
- Faça backup de `/var/lib/lab-m3d/` se o cadastro de membros importar. Perder
  o arquivo `segredo` derruba todas as sessões, mas não perde as contas.

## Diagnóstico

| Sintoma | O que olhar |
| --- | --- |
| serviço em falha | `journalctl -u lab-m3d -n 50` |
| nginx não recarrega | `nginx -t` aponta a linha com erro |
| certbot falha | o DNS precisa resolver para este servidor e a porta 80 precisa estar aberta |
| domínio não abre | compare `getent ahostsv4 lab.m3d.pro` com `hostname -I` |
| porta ocupada | o instalador pula para a próxima livre e imprime qual usou |
| ninguém consegue entrar | `sudo python3 /opt/lab-m3d/serve.py --listar` mostra situação de cada conta |
| perdeu o acesso de admin | `sudo python3 /opt/lab-m3d/serve.py --criar-admin seu@email` redefine a senha |
| login diz que não foi possível | `--diagnostico` no servidor; quase sempre é versão antiga sem o módulo de contas |
| quer refazer a instalação | pare o serviço, apague `/var/lib/lab-m3d/membros.json`, suba de novo: volta ao modo de instalação |
