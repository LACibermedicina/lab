# Login com Google e Apple

O servidor só mostra os botões quando encontra as credenciais. Sem elas, nada
quebra: a tela de entrada continua funcionando com e-mail e senha.

## Antes de tudo: HTTPS é obrigatório

Google e Apple exigem que o endereço de retorno seja `https://` num domínio
real. **Não funciona por IP nem por HTTP.** Então, antes de configurar:

1. Crie o registro DNS do tipo **A** apontando `lab` para `159.223.22.82`.
2. Rode a instalação com domínio e e-mail, para o certificado sair:

```
sudo bash /opt/lab-m3d/deploy/instalar.sh --dominio lab.m3d.pro --email voce@m3d.pro
```

3. Confirme que `https://lab.m3d.pro` abre antes de seguir.

## Google

1. Abra o Google Cloud Console e crie um projeto.
2. Em **APIs e serviços → Tela de permissão OAuth**, configure a tela. Tipo
   **Externo**, nome do app `lab.m3d.pro`, e-mail de suporte, e domínio
   autorizado `m3d.pro`.
3. Em **Credenciais → Criar credenciais → ID do cliente OAuth**, tipo
   **Aplicativo da Web**.
4. Em **URIs de redirecionamento autorizados**, cole exatamente:

```
https://lab.m3d.pro/api/oauth/google/retorno
```

5. Guarde o **ID do cliente** e a **chave secreta**.

Enquanto o app estiver em modo de teste, só as contas listadas em "Usuários de
teste" conseguem entrar. Para liberar a qualquer pessoa, publique o app.

## Apple

Mais trabalhoso e **exige o Apple Developer Program, que é pago** (cerca de
US$ 99 por ano). Se não tiver, configure só o Google: o servidor mostra apenas
o botão que estiver configurado.

1. No portal da Apple, crie um **App ID** e habilite *Sign in with Apple*.
2. Crie um **Services ID** — esse identificador é o seu `LAB_APPLE_ID`.
3. Em *Configure*, registre o domínio `lab.m3d.pro` e a URL de retorno:

```
https://lab.m3d.pro/api/oauth/apple/retorno
```

4. Crie uma **Key** com *Sign in with Apple* habilitado e baixe o arquivo
   `.p8`. Anote o **Key ID** e o seu **Team ID**.
5. A Apple não usa uma senha fixa: o "client secret" é um JWT assinado com essa
   chave, com validade máxima de seis meses. Gere-o numa máquina sua:

```
pip install pyjwt cryptography
python3 - <<'EOF'
import jwt, time
chave = open("AuthKey_SEUKEYID.p8").read()
print(jwt.encode(
    {"iss": "SEU_TEAM_ID", "iat": int(time.time()),
     "exp": int(time.time()) + 15552000,        # 180 dias
     "aud": "https://appleid.apple.com", "sub": "SEU_SERVICES_ID"},
    chave, algorithm="ES256", headers={"kid": "SEU_KEY_ID"}))
EOF
```

O texto impresso é o `LAB_APPLE_SECRET`. **Ele expira**: marque no calendário
para gerar outro antes dos seis meses, senão o botão da Apple para de funcionar.

## Instalar as credenciais no servidor

```
sudo bash /opt/lab-m3d/deploy/credenciais.sh
```

O script pergunta cada valor, grava em `/etc/lab-m3d.env` com permissão `600`,
e reinicia o serviço. Nada vai para o repositório — `.gitignore` já bloqueia
arquivos de ambiente.

Para conferir depois:

```
curl -s https://lab.m3d.pro/api/oauth/provedores
```

Deve listar os provedores configurados.

## Como o acesso funciona

- **Primeira conta do servidor:** quem entrar por Google ou Apple vira
  administrador, do mesmo jeito que o primeiro acesso sem senha.
- **Conta já aprovada com o mesmo e-mail:** entra direto, mesmo que tenha sido
  criada com senha. O vínculo é pelo e-mail.
- **E-mail novo:** cria cadastro pendente e avisa que um administrador precisa
  aprovar. Ninguém entra sozinho.
- **E-mail não verificado no provedor:** recusado.

## Se der errado

| O que aparece | O que é |
|---|---|
| `redirect_uri_mismatch` | A URL no console não bate com a daqui, caractere por caractere. |
| Botão não aparece | Falta credencial, ou falta `LAB_BASE`. Veja `/api/oauth/provedores`. |
| `aviso=expirado` | Passaram mais de 15 minutos entre clicar e voltar. Recomece. |
| `aviso=falhou` | O provedor recusou a troca do código. O motivo está em `journalctl -u lab-m3d`. |
| Apple parou de funcionar sozinha | O JWT de seis meses expirou. Gere outro. |

## Se você já tem um proxy reverso

Se o TLS dos seus subdomínios já é resolvido por outro proxy (Nginx Proxy
Manager, Traefik, Caddy, ou um nginx seu), **não use o nginx do instalador** —
os dois brigariam pela porta 443. Instale só o serviço:

```
sudo bash /opt/lab-m3d/deploy/instalar.sh --atras-de-proxy --porta 8099
```

Isso faz três coisas: não instala nem configura nginx; escuta em `0.0.0.0:8099`,
para o proxy alcançar; e marca o cookie de sessão como `Secure` e lê o IP real
do cliente, já que quem termina o TLS é o proxy.

No seu proxy, aponte `lab.m3d.pro` para `http://159.223.22.82:8099` e repasse os
cabeçalhos de origem:

```
proxy_set_header Host              $host;
proxy_set_header X-Real-IP         $remote_addr;
proxy_set_header X-Forwarded-For   $proxy_add_x_forwarded_for;
proxy_set_header X-Forwarded-Proto $scheme;
```

Em painel gráfico, as opções costumam se chamar *Block Common Exploits* e
*Websockets* — nenhuma é necessária — e o repasse de cabeçalhos é padrão.

Sem `X-Real-IP` ou `X-Forwarded-For`, o servidor vê só o IP do proxy e o
limitador de tentativas de login passaria a valer para todo mundo junto: três
erros de uma pessoa barrariam as outras.

O `LAB_BASE` continua sendo `https://lab.m3d.pro`, porque é o endereço que o
navegador usa e o que o Google precisa ver no retorno.

---

# Opção B: Firebase Authentication

Se você já usa Firebase em outro projeto seu, esta via é mais simples e
compartilha a mesma base de contas.

## O que muda

O navegador faz o login pelo SDK do Firebase, numa janela do próprio Google, e
manda o `idToken` resultante para o servidor. A verificação é delegada ao
Google pelo `accounts:lookup`: token inválido, expirado ou de outro projeto é
recusado por ele. O servidor continua sem precisar de biblioteca de
criptografia.

Os botões na tela são **os mesmos**. Muda só o que acontece ao clicar: com
Firebase configurado, ele assume; sem ele, vale o fluxo direto da Opção A.

## O que o Firebase resolve e o que não resolve

| | |
|---|---|
| **Resolve** | O `redirect_uri` passa a ser do Firebase, não do seu domínio. Uma base de contas só, se você já usa Firebase. Outros provedores depois (Microsoft, GitHub, telefone) sem mexer no servidor. |
| **Não resolve** | A Apple continua exigindo o programa pago. O domínio ainda precisa existir em DNS e estar em *Authorized domains*. |

## Passo a passo

1. No console do Firebase, **Authentication → Sign-in method**, habilite
   **Google**. Habilite **Apple** se tiver conta de desenvolvedor.
2. Em **Authentication → Settings → Authorized domains**, acrescente
   `lab.m3d.pro`. Sem isso o login falha com `auth/unauthorized-domain`.
3. Em **Configurações do projeto → Seus aplicativos**, crie um app **Web** se
   ainda não houver, e copie `projectId`, `apiKey`, `appId` e
   `messagingSenderId`.
4. No servidor:

```
sudo bash /opt/lab-m3d/deploy/credenciais.sh
```

Responda o bloco do Firebase e deixe Google e Apple em branco.

Esses quatro valores são públicos por desenho — vão no HTML de qualquer
aplicativo web do Firebase. O que protege o projeto são os domínios
autorizados e as regras, não o sigilo da `apiKey`.

## Como fica o acesso

Igual à Opção A: primeira conta do servidor vira administrador, e-mail já
aprovado entra direto, e-mail novo fica pendente de aprovação, e-mail não
verificado é recusado. O vínculo continua sendo pelo e-mail, então quem
entrava com senha pode passar a entrar pelo Firebase sem perder a conta.

| O que aparece | O que é |
|---|---|
| `auth/unauthorized-domain` | Falta o domínio em *Authorized domains*. |
| "Não consegui carregar o Firebase" | O navegador não alcançou `gstatic.com`. |
| "O Firebase recusou esse acesso" | Token inválido ou de outro projeto. Veja `journalctl -u lab-m3d`. |
