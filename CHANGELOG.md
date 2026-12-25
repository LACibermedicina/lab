# Histórico de versões

Versionamento semântico: `MAIOR.MENOR.CORREÇÃO`. A versão vive no arquivo
`VERSION`, na raiz, e é lida pelo servidor em tempo de execução — confira com
`python3 serve.py --versao` ou em `GET /api/estado`.

A numeração começa em 2.x porque as primeiras publicações já circularam
identificadas como `labm3d/2.0` e `labm3d/2.1` no cabeçalho do servidor.
Renumerar para 1.0 depois disso confundiria quem já viu aqueles números.

## 2.6.0 — 25 de dezembro de 2026

O sistema passa a operar, e não apenas a apresentar o projeto.

**Novo**
- **Registro de acidentes** com as três horas — picada, chegada e primeira
  ampola. Cada hora tem um botão **Agora**, de um toque, e o intervalo aparece
  na hora, marcado em amarelo quando passa do parâmetro de 1h30 da NT Conjunta
  nº 127/2026. Só código e tipo são obrigatórios: registro incompleto vale mais
  que registro nenhum.
- **Cadastro de unidades** com tipo, horário, cadeia de frio e soro disponível.
- **Painel de indicadores** calculado a partir do que foi registrado: mediana
  até a primeira ampola, proporção dentro de 1h30, completude dos três
  carimbos, capacidade instalada. Nada estimado.
- **Fila local**: sem conexão, o registro fica guardado no aparelho, com aviso
  visível, e sobe sozinho quando a rede volta. Conexão ruim não perde registro.
- **Manual do sistema** em `manual.html`, escrito para quem usa na unidade.

**Privacidade, por desenho**
- Não existe campo para nome, CPF, cartão do SUS, endereço, nome da mãe ou
  prontuário. Não é validação que se afrouxe: o dado não tem onde ser
  guardado, e uma tentativa de enviá-lo é recusada com explicação. O vínculo
  com a pessoa é o código que a unidade já mantém no papel, fora do sistema.
- Casos exigem conta para serem lidos. Unidades ficam abertas, por serem
  informação de serviço.

**Acessibilidade**
- Alvos de toque de 52px, rótulo em todos os 43 campos, navegação por teclado
  nas abas, foco visível, regiões `aria-live` para cada retorno, respeito a
  `prefers-reduced-motion` e a `prefers-contrast`, e layout que funciona a
  partir de 320px.

## 2.5.1 — 25 de dezembro de 2026

Conserta o 502 por desencontro de porta.

**Corrigido**
- `deploy/acesso.sh` passa a comparar a porta para onde o nginx envia com a
  porta em que o serviço realmente está, e corrige o vhost quando divergem.
  É a causa clássica de 502 aqui: uma reinstalação subiu o serviço noutra
  porta e o vhost ficou apontando para a antiga — nginx de pé, serviço de pé,
  e mesmo assim o visitante vê 502. Um arquivo de configuração que não foi
  escrito pelo instalador não é editado: o script diz qual linha trocar.
  A recarga do nginx só acontece se `nginx -t` passar.

## 2.5.0 — 25 de dezembro de 2026

Firebase Authentication como alternativa ao fluxo direto.

**Novo**
- Login pelo **Firebase Authentication**. O navegador autentica pelo SDK e
  manda o `idToken`; o servidor delega a verificação ao Google pelo
  `accounts:lookup`, sem precisar de biblioteca de criptografia. Recusa token
  inválido, expirado, de outro projeto ou com e-mail não verificado.
- `GET /api/oauth/provedores` passa a informar o modo, `firebase` ou `direto`,
  e a configuração pública do cliente quando for Firebase.
- `deploy/credenciais.sh` pergunta também os quatro valores do Firebase.

**Alterado**
- Os botões de Google e Apple são os mesmos nos dois modos: muda apenas o que
  acontece ao clicar. Com Firebase configurado, ele assume; sem ele, vale o
  fluxo direto. Se o SDK não carregar, a página avisa e os botões voltam a
  apontar para o fluxo direto.

## 2.4.1 — 25 de dezembro de 2026

Suporte a proxy reverso externo.

**Novo**
- `--atras-de-proxy` no instalador, para quem já tem Nginx Proxy Manager,
  Traefik, Caddy ou nginx próprio terminando o TLS. Instala só o serviço, sem
  disputar a porta 443, escuta em `0.0.0.0`, marca o cookie como `Secure` e
  lê o IP real do cliente.
- `LAB_PROXY=1` faz o servidor ler `X-Real-IP` ou a última entrada de
  `X-Forwarded-For`. Os cabeçalhos só são considerados quando essa variável
  está ligada, porque qualquer cliente pode forjá-los.

**Corrigido**
- Atrás de proxy reverso, o limitador de tentativas de login via sempre o IP
  do proxy. Três erros de uma pessoa barrariam todas as outras por cinco
  minutos. Agora o limite é por cliente de verdade.

## 2.4.0 — 25 de dezembro de 2026

Login com Google e Apple, e revisão do cenário de produção.

**Novo**
- **Entrar com Google** e **Entrar com Apple** (OpenID Connect, fluxo de
  código). Os botões só aparecem quando o servidor encontra as credenciais;
  sem elas nada muda. O vínculo é pelo e-mail: conta já aprovada entra direto,
  e-mail novo cria cadastro pendente de aprovação, e a primeira conta do
  servidor vira administrador. E-mail não verificado no provedor é recusado.
- `deploy/credenciais.sh`, que pergunta cada credencial e grava em
  `/etc/lab-m3d.env` com permissão 600, fora do repositório.
- `deploy/oauth.md`, com o passo a passo nos consoles do Google e da Apple,
  incluindo o aviso de que a Apple exige programa pago e que seu client secret
  é um JWT que expira em seis meses.

**Alterado**
- **Base factual revisada.** Cinco números novos, todos com fonte e link: os
  quatro laboratórios produtores e o fato de que até março de 2025 apenas o
  Butantan produzia; a reinauguração da fábrica da Funed e os cerca de 40% da
  demanda nacional; a capacidade do Butantan indo de 600 mil para 1,2 milhão
  de frascos por ano; o investimento federal de R$ 1,4 bilhão anunciado em
  fevereiro de 2026; e os preços unitários de aquisição no contrato federal.
- A apresentação passa a abrir com um bloco explicando que **o gargalo nacional
  se deslocou** da produção para a distribuição, o que enfraquece o argumento
  de escassez de soro e fortalece o argumento territorial. Dizer isso é mais
  honesto do que manter a moldura antiga.

## 2.3.0 — 24 de dezembro de 2026

Formação técnica, aspectos sociais e linha do tempo.

**Novo**
- **Formação técnica**: modelo pedagógico em cinco princípios e sete trilhas
  para a equipe local nos pontos de referência (herpetocultura e extração,
  manejo equino, atendimento ao acidentado, notificação e vigilância, operação
  aérea e cadeia de frio, teleconsultoria, primeiros cuidados no território).
  Cada trilha traz pré-requisitos, progressão em quatro degraus, carga de
  referência, critério de aprovação, quem certifica, recertificação e o risco
  próprio da trilha.
- **Aspectos sociais e custos associados**, estágio a estágio: os custos que
  não aparecem em planilha de equipamento, quem os paga, o risco social de
  cada fase, a mitigação pactuada e o indicador que a acompanha.
- **Linha do tempo interativa**: os quatro estágios em doze meses. Clicar em um
  estágio mostra as sprints, as trilhas que começam, os custos sociais que
  aparecem e o que precisa estar coberto antes de avançar. Lê o mesmo estado
  das sprints marcadas no Roadmap.
- **Painel de entrada** reconstruído como dashboard iconizado e animado, com
  acesso direto a cada seção e ao livro completo.
- Roteamento por âncora na plataforma: `plataforma.html#formacao` abre a seção
  direto, o que torna o painel navegável.

**Alterado**
- O livro passou de 12 para 15 capítulos, com os três novos entre o roadmap e
  as vias de licitação. Continua aberto, sem senha e sem cadastro.

## 2.2.1 — 24 de dezembro de 2026

Destrava o primeiro acesso em servidor configurado por versão antiga.

**Novo**
- `deploy/acesso.sh`: um comando que atualiza, reaplica a configuração, abre o
  acesso pelo IP enquanto o DNS não aponta, confere que o servidor responde e
  imprime o endereço exato do primeiro acesso. Avisa quando a autenticação
  básica do nginx está pedindo senha antes de a página carregar, e diz qual é
  o usuário. Com `--criar-admin`, cria a conta ali mesmo, sem navegador.

**Corrigido**
- O servidor morria na subida quando o diretório de estado não aceitava
  escrita — o caso de um unit gerado antes do módulo de contas, sem
  `StateDirectory` nem `ReadWritePaths`, com o processo rodando sem
  privilégio e `/var/lib` em leitura. Agora ele procura o primeiro diretório
  gravável, segue funcionando e avisa no log, no `--diagnostico` e em
  `/api/estado`. O primeiro acesso deixa de depender disso.

## 2.2.0 — 24 de dezembro de 2026

Versionamento próprio e correções que destravaram a instalação no servidor.

**Novo**
- Arquivo `VERSION` como fonte única, lido pelo servidor junto com o commit
  curto do clone. Aparece em `/api/estado`, no `--diagnostico`, no cabeçalho
  HTTP e no rodapé da página inicial.
- `serve.py --versao`.
- `--com-ip` no instalador: põe o IP do servidor no `server_name`, para abrir
  o site enquanto o DNS do subdomínio não aponta.
- `--sem-senha` remove a autenticação básica do nginx.
- `--criar-admin` sem argumentos pergunta e-mail e senha no terminal, com a
  senha oculta, e aceita apelidos como `--criar-ad`.

**Corrigido**
- O instalador parava em silêncio antes de configurar o nginx. Eram três
  armadilhas de `set -e` com `pipefail`: `teste && comando` no fim de um
  bloco, substituições com `grep` ou `getent` sem resultado, e uma contagem
  de sites feita com pipe.
- `atualizar.sh` tratava qualquer argumento como nome de branch. Duas linhas
  coladas emendadas viravam `git fetch origin sudo`. Agora valida, ignora o
  que não é nome de branch e confere a referência no remoto.
- `instalar.sh --local` com origem igual ao destino apagava `public/` antes
  de copiá-la de volta.
- A reinstalação pulava para a porta seguinte porque o próprio serviço no ar
  ocupava a atual. Agora reaproveita a porta do unit.
- O certbot não é repetido quando o certificado já existe.
- Uma opção desconhecida no `serve.py` subia o servidor por engano; agora
  imprime a ajuda e sai.
- `--senha` verifica o formato e falha com mensagem clara se o `htpasswd` não
  funcionar.
- `atualizar.sh` passou a reaplicar a configuração inteira, não só trocar
  arquivos: um serviço instalado por versão anterior não tem o diretório de
  estado que o cadastro precisa.

## 2.1.0 — 24 de dezembro de 2026

Primeiro acesso sem senha.

- Servidor sem nenhuma conta entra em modo de instalação: `/inicio.html` abre
  uma sessão provisória de administrador com um clique e a etapa seguinte cria
  a conta definitiva. Criada a conta, o modo fecha e a sessão provisória deixa
  de valer na mesma hora.
- `/entrar.html`, `/cadastro.html` e `/admin.html` redirecionam para
  `/inicio.html` enquanto não há conta.
- `serve.py --diagnostico`.
- As telas de acesso detectam um servidor rodando versão sem o módulo de
  contas e dizem o que rodar.

## 2.0.0 — 24 de dezembro de 2026

Contas, com visitante, membro e administrador.

- Cadastro com aprovação: quem pede acesso entra como pendente.
- Senhas em PBKDF2-HMAC-SHA256, sal próprio, 240 mil iterações.
- Sessão em cookie assinado com HMAC, `HttpOnly`, `SameSite=Lax`, 12 horas,
  `Secure` quando há HTTPS. Três falhas em cinco minutos barram o IP.
- `/admin.html` para aprovar, recusar, remover e promover.
- Telas de acesso ilustradas e animadas: território com a rede pulsando, voo
  cruzando o mapa, serpente que se desenha e frasco que enche conforme a
  força da senha.
- Estado em `/var/lib/lab-m3d`, modo 0700, via `StateDirectory` do systemd.
- Caminhos de recurso passaram a ser relativos.

## 1.0.0 — 24 de dezembro de 2026

Publicação inicial, site estático.

- Plataforma de Projeto: engajamento por nível, pontos críticos, participantes
  e vagas, custos, previsões, indicadores, sprints, licitações e captação, com
  exportação do livro em PDF.
- Mapeamento territorial em três escalas, com epidemiologia, rede proposta,
  cálculo de módulos de apoio, cadastro territorial, treinamento integrado e
  internacionalização.
- Servidor estático sem dependências e instalação autoconfigurável com nginx,
  verificação de DNS e TLS.
