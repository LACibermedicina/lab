#!/usr/bin/env python3
"""
Servidor do lab.m3d.pro.

Serve a pasta public/ e mantém um cadastro simples de membros, com três
níveis de acesso:

  visitante  qualquer pessoa, sem conta: vê a apresentação e o mapeamento
  membro     conta aprovada: vê também o modo de administração do projeto
  admin      aprova ou recusa pedidos de cadastro

Só biblioteca padrão do Python 3. Os dados ficam em um arquivo JSON no
diretório de estado do serviço.

Variáveis de ambiente:
  LAB_PORT   porta de escuta                      (padrão 8099)
  LAB_ROOT   pasta a servir                       (padrão ./public)
  LAB_HOST   interface                            (padrão 0.0.0.0)
  LAB_DADOS  diretório de estado                  (padrão /var/lib/lab-m3d)
  LAB_HTTPS  1 se houver HTTPS na frente          (marca o cookie como Secure)

Linha de comando:
  python3 serve.py --criar-admin EMAIL [SENHA]   cria ou promove um admin
  python3 serve.py --listar                      lista os cadastros
"""

import base64
import hashlib
import hmac
import json
import os
import re
import secrets
import sys
import threading
import time
from functools import partial
from http import HTTPStatus
from http.cookies import SimpleCookie
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.environ.get("LAB_ROOT") or os.path.join(AQUI, "public")
PORTA = int(os.environ.get("LAB_PORT", "8099"))
HOST = os.environ.get("LAB_HOST", "0.0.0.0")
DADOS = os.environ.get("LAB_DADOS", "/var/lib/lab-m3d")
HTTPS = os.environ.get("LAB_HTTPS", "0") == "1"

ARQ_VERSAO = os.path.join(AQUI, "VERSION")


def _escolher_dados(preferido):
    """Primeiro diretório de estado que aceita escrita.

    Um serviço configurado por uma versão antiga pode rodar sem permissão em
    /var/lib. Em vez de morrer na subida, o servidor cai para a próxima opção
    e avisa, para que o primeiro acesso nunca fique inacessível.
    """
    tentativas = []
    for cand in (preferido, "/var/lib/lab-m3d", os.path.join(AQUI, "dados"),
                 "/tmp/lab-m3d"):
        if cand in tentativas:
            continue
        tentativas.append(cand)
        try:
            os.makedirs(cand, mode=0o700, exist_ok=True)
            teste = os.path.join(cand, ".escrita")
            with open(teste, "w") as f:
                f.write("1")
            os.remove(teste)
            return cand, cand != preferido
        except OSError:
            continue
    return preferido, True


DADOS, DADOS_ALTERNATIVO = _escolher_dados(DADOS)
ARQ_MEMBROS = os.path.join(DADOS, "membros.json")
ARQ_SEGREDO = os.path.join(DADOS, "segredo")

COOKIE = "labsess"
USUARIO_INSTALACAO = "__instalacao__"   # sessão provisória do primeiro acesso
DURACAO = 12 * 3600          # sessão de 12 horas
CORPO_MAX = 16 * 1024        # corpo de requisição máximo
PBKDF2_ITER = 240_000

# páginas que exigem conta aprovada
PROTEGIDAS = {"/admin.html"}
# páginas que só o admin abre
SO_ADMIN = {"/admin.html"}
# páginas de acesso normal: escondidas enquanto não existe nenhuma conta
SO_COM_CONTA = {"/entrar.html", "/cadastro.html"}

def _ler_versao():
    """Versão do arquivo VERSION, com o commit curto quando é um clone git."""
    try:
        with open(ARQ_VERSAO, encoding="utf-8") as f:
            v = f.read().strip()
    except OSError:
        v = "0.0.0"
    commit = ""
    try:
        with open(os.path.join(AQUI, ".git", "HEAD"), encoding="utf-8") as f:
            cabeca = f.read().strip()
        if cabeca.startswith("ref: "):
            with open(os.path.join(AQUI, ".git", cabeca[5:]), encoding="utf-8") as f:
                commit = f.read().strip()[:7]
        else:
            commit = cabeca[:7]
    except OSError:
        pass
    return v, commit


VERSAO, COMMIT = _ler_versao()
VERSAO_LONGA = VERSAO + ("+" + COMMIT if COMMIT else "")

_trava = threading.Lock()
_tentativas = {}             # ip -> [carimbos de tempo de falha]


# --------------------------------------------------------------- estado
def _garantir_dir():
    os.makedirs(DADOS, mode=0o700, exist_ok=True)


def segredo():
    """Chave de assinatura dos cookies. Criada na primeira execução."""
    _garantir_dir()
    if not os.path.exists(ARQ_SEGREDO):
        tmp = ARQ_SEGREDO + ".tmp"
        with open(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
            f.write(secrets.token_hex(32))
        os.replace(tmp, ARQ_SEGREDO)
    with open(ARQ_SEGREDO) as f:
        return f.read().strip().encode()


def ler_membros():
    _garantir_dir()
    if not os.path.exists(ARQ_MEMBROS):
        return {}
    try:
        with open(ARQ_MEMBROS, encoding="utf-8") as f:
            return json.load(f)
    except (ValueError, OSError):
        return {}


def gravar_membros(m):
    _garantir_dir()
    tmp = ARQ_MEMBROS + ".tmp"
    with open(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf-8") as f:
        json.dump(m, f, ensure_ascii=False, indent=2)
    os.replace(tmp, ARQ_MEMBROS)


def em_instalacao():
    """Verdadeiro enquanto o servidor não tem nenhuma conta."""
    return len(ler_membros()) == 0


# ------------------------------------------------------------- senhas
def cifrar(senha, sal=None):
    sal = sal or secrets.token_hex(16)
    dk = hashlib.pbkdf2_hmac("sha256", senha.encode(), sal.encode(), PBKDF2_ITER)
    return sal, dk.hex()


def confere_senha(senha, sal, esperado):
    _, obtido = cifrar(senha, sal)
    return hmac.compare_digest(obtido, esperado)


# ------------------------------------------------------------- sessão
def assinar(email):
    exp = str(int(time.time()) + DURACAO)
    corpo = base64.urlsafe_b64encode(email.encode()).decode().rstrip("=") + "." + exp
    mac = hmac.new(segredo(), corpo.encode(), hashlib.sha256).hexdigest()
    return corpo + "." + mac


def verificar(token):
    try:
        b64, exp, mac = token.split(".")
    except (ValueError, AttributeError):
        return None
    corpo = b64 + "." + exp
    esperado = hmac.new(segredo(), corpo.encode(), hashlib.sha256).hexdigest()
    if not hmac.compare_digest(mac, esperado):
        return None
    if int(exp) < time.time():
        return None
    pad = "=" * (-len(b64) % 4)
    try:
        return base64.urlsafe_b64decode(b64 + pad).decode()
    except Exception:
        return None


# ------------------------------------------------------------ validação
RE_EMAIL = re.compile(r"^[^@\s]+@[^@\s]+\.[A-Za-z]{2,}$")


def valida_cadastro(d):
    nome = (d.get("nome") or "").strip()
    email = (d.get("email") or "").strip().lower()
    senha = d.get("senha") or ""
    if len(nome) < 3:
        return "Informe o nome completo."
    if not RE_EMAIL.match(email) or len(email) > 160:
        return "E-mail inválido."
    if len(senha) < 10:
        return "A senha precisa de pelo menos 10 caracteres."
    if len(senha) > 200:
        return "Senha longa demais."
    return None


def limitado(ip):
    """Três falhas em cinco minutos barram o IP por mais cinco."""
    agora = time.time()
    with _trava:
        xs = [t for t in _tentativas.get(ip, []) if agora - t < 300]
        _tentativas[ip] = xs
        return len(xs) >= 3


def marcar_falha(ip):
    with _trava:
        _tentativas.setdefault(ip, []).append(time.time())


# ------------------------------------------------------------ handler
class Handler(SimpleHTTPRequestHandler):
    server_version = "labm3d/" + VERSAO
    sys_version = ""

    # ---------- utilidades
    def quem(self):
        bruto = self.headers.get("Cookie")
        if not bruto:
            return None
        try:
            c = SimpleCookie(bruto)
        except Exception:
            return None
        if COOKIE not in c:
            return None
        email = verificar(c[COOKIE].value)
        if not email:
            return None
        if email == USUARIO_INSTALACAO:
            # só vale enquanto nenhuma conta existe; some no instante em que
            # a primeira é criada
            if em_instalacao():
                return {"email": "", "nome": "Primeiro acesso", "organizacao": "",
                        "papel": "admin", "provisorio": True}
            return None
        m = ler_membros().get(email)
        if not m or m.get("status") != "aprovado":
            return None
        return {"email": email, "nome": m.get("nome", ""),
                "organizacao": m.get("organizacao", ""),
                "papel": m.get("papel", "membro")}

    def json_resp(self, codigo, dados, cookie=None):
        corpo = json.dumps(dados, ensure_ascii=False).encode("utf-8")
        self.send_response(codigo)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(corpo)))
        self.send_header("Cache-Control", "no-store")
        if cookie:
            self.send_header("Set-Cookie", cookie)
        self.end_headers()
        self.wfile.write(corpo)

    def redirecionar(self, destino):
        self.send_response(HTTPStatus.FOUND)
        self.send_header("Location", destino)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def ler_json(self):
        try:
            n = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            return None
        if n <= 0 or n > CORPO_MAX:
            return None
        try:
            return json.loads(self.rfile.read(n).decode("utf-8"))
        except Exception:
            return None

    def cookie_sessao(self, token, apagar=False):
        partes = [f"{COOKIE}={'' if apagar else token}", "Path=/", "HttpOnly", "SameSite=Lax"]
        if HTTPS:
            partes.append("Secure")
        partes.append("Max-Age=0" if apagar else f"Max-Age={DURACAO}")
        return "; ".join(partes)

    # ---------- rotas da API
    def do_POST(self):
        rota = self.path.split("?")[0]
        ip = self.client_address[0]

        if rota == "/api/cadastro":
            d = self.ler_json() or {}
            erro = valida_cadastro(d)
            if erro:
                return self.json_resp(400, {"erro": erro})
            email = d["email"].strip().lower()
            with _trava:
                m = ler_membros()
                if email in m:
                    # resposta igual para e-mail novo e repetido, para não
                    # revelar quem já está cadastrado
                    return self.json_resp(200, {"ok": True, "status": "pendente"})
                sal, hsh = cifrar(d["senha"])
                primeiro = len(m) == 0
                m[email] = {
                    "nome": d["nome"].strip()[:120],
                    "organizacao": (d.get("organizacao") or "").strip()[:120],
                    "motivo": (d.get("motivo") or "").strip()[:500],
                    "sal": sal, "hash": hsh,
                    "papel": "admin" if primeiro else "membro",
                    "status": "aprovado" if primeiro else "pendente",
                    "criado": int(time.time()),
                }
                gravar_membros(m)
            if primeiro:
                self.log_message("primeiro cadastro virou admin: %s", email)
                return self.json_resp(200, {"ok": True, "status": "aprovado", "primeiro": True})
            return self.json_resp(200, {"ok": True, "status": "pendente"})

        if rota == "/api/instalar/entrar":
            if not em_instalacao():
                return self.json_resp(409, {"erro": "A instalação já foi concluída."})
            self.log_message("primeiro acesso aberto a partir de %s", ip)
            return self.json_resp(200, {"ok": True},
                                  cookie=self.cookie_sessao(assinar(USUARIO_INSTALACAO)))

        if rota == "/api/instalar/criar":
            if not em_instalacao():
                return self.json_resp(409, {"erro": "A instalação já foi concluída."})
            eu = self.quem()
            if not eu or not eu.get("provisorio"):
                return self.json_resp(403, {"erro": "Abra o primeiro acesso antes de criar a conta."})
            d = self.ler_json() or {}
            erro = valida_cadastro(d)
            if erro:
                return self.json_resp(400, {"erro": erro})
            email = d["email"].strip().lower()
            with _trava:
                if not em_instalacao():
                    return self.json_resp(409, {"erro": "A instalação já foi concluída."})
                sal, hsh = cifrar(d["senha"])
                gravar_membros({email: {
                    "nome": d["nome"].strip()[:120],
                    "organizacao": (d.get("organizacao") or "").strip()[:120],
                    "motivo": "Conta criada no primeiro acesso ao servidor",
                    "sal": sal, "hash": hsh,
                    "papel": "admin", "status": "aprovado",
                    "criado": int(time.time()),
                }})
            self.log_message("conta de administrador criada: %s", email)
            return self.json_resp(200, {"ok": True, "email": email},
                                  cookie=self.cookie_sessao(assinar(email)))

        if rota == "/api/entrar":
            if limitado(ip):
                return self.json_resp(429, {"erro": "Muitas tentativas. Espere cinco minutos."})
            d = self.ler_json() or {}
            email = (d.get("email") or "").strip().lower()
            senha = d.get("senha") or ""
            m = ler_membros().get(email)
            if not m or not confere_senha(senha, m.get("sal", ""), m.get("hash", "")):
                marcar_falha(ip)
                return self.json_resp(401, {"erro": "E-mail ou senha incorretos."})
            if m.get("status") == "pendente":
                return self.json_resp(403, {"erro": "Cadastro ainda aguardando aprovação."})
            if m.get("status") != "aprovado":
                return self.json_resp(403, {"erro": "Acesso não liberado."})
            return self.json_resp(200,
                {"ok": True, "nome": m.get("nome"), "papel": m.get("papel", "membro")},
                cookie=self.cookie_sessao(assinar(email)))

        if rota == "/api/sair":
            return self.json_resp(200, {"ok": True}, cookie=self.cookie_sessao("", apagar=True))

        if rota in ("/api/aprovar", "/api/recusar", "/api/remover"):
            eu = self.quem()
            if not eu or eu["papel"] != "admin":
                return self.json_resp(403, {"erro": "Só um admin faz isso."})
            d = self.ler_json() or {}
            alvo = (d.get("email") or "").strip().lower()
            with _trava:
                m = ler_membros()
                if alvo not in m:
                    return self.json_resp(404, {"erro": "Cadastro não encontrado."})
                if alvo == eu["email"]:
                    return self.json_resp(400, {"erro": "Você não pode alterar a própria conta aqui."})
                if rota == "/api/aprovar":
                    m[alvo]["status"] = "aprovado"
                    if d.get("papel") in ("membro", "admin"):
                        m[alvo]["papel"] = d["papel"]
                elif rota == "/api/recusar":
                    m[alvo]["status"] = "recusado"
                else:
                    del m[alvo]
                gravar_membros(m)
            self.log_message("%s: %s por %s", rota, alvo, eu["email"])
            return self.json_resp(200, {"ok": True})

        self.send_error(HTTPStatus.NOT_FOUND)

    def do_GET(self):
        rota = self.path.split("?")[0]

        if rota == "/api/estado":
            return self.json_resp(200, {"instalacao": em_instalacao(),
                                        "contas": len(ler_membros()),
                                        "versao": VERSAO,
                                        "commit": COMMIT,
                                        "versao_longa": VERSAO_LONGA,
                                        "estado_alternativo": DADOS_ALTERNATIVO})

        if rota == "/api/eu":
            eu = self.quem()
            return self.json_resp(200, eu or {"papel": "visitante"})

        if rota == "/api/membros":
            eu = self.quem()
            if not eu or eu["papel"] != "admin":
                return self.json_resp(403, {"erro": "Só um admin vê a lista."})
            m = ler_membros()
            lista = [{"email": e, "nome": v.get("nome"), "organizacao": v.get("organizacao"),
                      "motivo": v.get("motivo"), "papel": v.get("papel"),
                      "status": v.get("status"), "criado": v.get("criado")}
                     for e, v in sorted(m.items(), key=lambda kv: kv[1].get("criado", 0), reverse=True)]
            return self.json_resp(200, {"membros": lista})

        # enquanto não há conta nenhuma, tudo converge para o primeiro acesso
        if em_instalacao() and rota in SO_COM_CONTA:
            return self.redirecionar("/inicio.html")
        if not em_instalacao() and rota == "/inicio.html":
            return self.redirecionar("/entrar.html")

        if rota in PROTEGIDAS:
            eu = self.quem()
            if not eu or (rota in SO_ADMIN and eu["papel"] != "admin"):
                destino = "/inicio.html" if em_instalacao() else "/entrar.html?proximo=" + rota
                return self.redirecionar(destino)

        return super().do_GET()

    # ---------- estáticos
    def translate_path(self, path):
        caminho = super().translate_path(path)
        if not os.path.exists(caminho) and not caminho.endswith((os.sep, ".html")):
            cand = caminho + ".html"
            if os.path.isfile(cand):
                return cand
        return caminho

    def end_headers(self):
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "SAMEORIGIN")
        self.send_header("Referrer-Policy", "strict-origin-when-cross-origin")
        if self.path.startswith("/api/"):
            pass
        elif self.path.endswith((".html", "/")) or "." not in self.path.rsplit("/", 1)[-1]:
            self.send_header("Cache-Control", "no-cache, must-revalidate")
        else:
            self.send_header("Cache-Control", "public, max-age=3600")
        super().end_headers()

    def list_directory(self, path):
        self.send_error(HTTPStatus.NOT_FOUND)
        return None

    def log_message(self, formato, *args):
        sys.stderr.write("%s %s\n" % (self.address_string(), formato % args))


# ------------------------------------------------------------ comandos
def cmd_criar_admin(argv):
    import getpass

    email = (argv[0].strip().lower() if argv else "")
    while not RE_EMAIL.match(email):
        if email:
            print("e-mail inválido: %s" % email)
        if not sys.stdin.isatty():
            sys.exit("uso: serve.py --criar-admin EMAIL [SENHA]")
        try:
            email = input("e-mail do administrador: ").strip().lower()
        except (EOFError, KeyboardInterrupt):
            sys.exit("\ncancelado")

    gerada = False
    if len(argv) > 1:
        senha = argv[1]
    elif sys.stdin.isatty():
        while True:
            try:
                senha = getpass.getpass("senha (mínimo 10, vazio para gerar uma): ")
            except (EOFError, KeyboardInterrupt):
                sys.exit("\ncancelado")
            if not senha:
                senha = secrets.token_urlsafe(12)
                gerada = True
                break
            if len(senha) < 10:
                print("curta demais: use pelo menos 10 caracteres")
                continue
            if getpass.getpass("repita a senha: ") != senha:
                print("as senhas não coincidem")
                continue
            break
    else:
        senha = secrets.token_urlsafe(12)
        gerada = True
    with _trava:
        m = ler_membros()
        sal, hsh = cifrar(senha)
        atual = m.get(email, {})
        atual.update({"nome": atual.get("nome") or email.split("@")[0],
                      "organizacao": atual.get("organizacao", ""),
                      "sal": sal, "hash": hsh, "papel": "admin", "status": "aprovado",
                      "criado": atual.get("criado", int(time.time()))})
        m[email] = atual
        gravar_membros(m)
    print("admin pronto: %s" % email)
    if gerada:
        print("senha gerada: %s" % senha)
        print("anote agora: ela não é mostrada de novo.")


def cmd_listar():
    m = ler_membros()
    if not m:
        print("nenhum cadastro")
        return
    print("%-34s %-22s %-9s %s" % ("e-mail", "nome", "papel", "situação"))
    for e, v in sorted(m.items(), key=lambda kv: kv[1].get("criado", 0)):
        print("%-34s %-22s %-9s %s" % (e[:34], (v.get("nome") or "")[:22],
                                       v.get("papel", ""), v.get("status", "")))


def cmd_diagnostico():
    ok = True

    def linha(rotulo, valor, bom=True):
        print("  %-28s %s%s" % (rotulo, valor, "" if bom else "   <-- verificar"))
        return bom

    print("\ndiagnóstico do lab.m3d.pro\n")
    print("versão do servidor:  %s" % VERSAO_LONGA)
    ok &= linha("pasta servida", RAIZ, os.path.isdir(RAIZ))
    ok &= linha("diretório de estado", DADOS, not DADOS_ALTERNATIVO)
    if DADOS_ALTERNATIVO:
        print("      o diretório preferido não aceita escrita; este é um substituto.")
        print("      corrija com: sudo bash /opt/lab-m3d/deploy/atualizar.sh")

    try:
        _garantir_dir()
        teste = os.path.join(DADOS, ".escrita")
        with open(teste, "w") as f:
            f.write("1")
        os.remove(teste)
        ok &= linha("estado gravável", "sim")
    except OSError as e:
        ok &= linha("estado gravável", "NÃO: %s" % e, False)

    faltando = [a for a in ("index.html", "entrar.html", "cadastro.html",
                            "inicio.html", "admin.html", "acesso.css",
                            "cena.js", "sessao.js")
                if not os.path.isfile(os.path.join(RAIZ, a))]
    ok &= linha("páginas de acesso", "todas presentes" if not faltando
                else "faltam: " + ", ".join(faltando), not faltando)

    m = ler_membros()
    linha("contas cadastradas", str(len(m)))
    if not m:
        print("\n  Nenhuma conta ainda: o servidor está em MODO DE INSTALAÇÃO.")
        print("  Abra http://SEU-ENDERECO/inicio.html e entre sem senha para criar a primeira.")
    else:
        admins = [e for e, v in m.items() if v.get("papel") == "admin" and v.get("status") == "aprovado"]
        pend = [e for e, v in m.items() if v.get("status") == "pendente"]
        ok &= linha("administradores ativos", ", ".join(admins) if admins else "NENHUM", bool(admins))
        linha("pedidos pendentes", str(len(pend)))
        if not admins:
            print("\n  Sem admin ativo. Recupere com:")
            print("    sudo python3 %s --criar-admin seu@email" % os.path.abspath(__file__))

    linha("cookie marcado Secure", "sim" if HTTPS else "não (sem HTTPS na frente)")
    print("\n%s\n" % ("tudo certo" if ok else "há itens a verificar acima"))


AJUDA = """
lab.m3d.pro — servidor e cadastro de membros

  python3 serve.py                      sobe o servidor
  python3 serve.py --criar-admin [EMAIL [SENHA]]
                                        cria ou promove um administrador;
                                        sem argumentos, pergunta no terminal
  python3 serve.py --listar             lista as contas
  python3 serve.py --diagnostico        confere a instalação
  python3 serve.py --versao             mostra a versão
  python3 serve.py --ajuda              mostra isto

Variáveis: LAB_PORT, LAB_ROOT, LAB_HOST, LAB_DADOS, LAB_HTTPS
"""


def main():
    if len(sys.argv) > 1:
        op = sys.argv[1]
        if op in ("--criar-admin", "--criar-ad", "--criaradmin", "--admin", "--criar"):
            return cmd_criar_admin(sys.argv[2:])
        if op in ("--listar", "--lista", "--list"):
            return cmd_listar()
        if op in ("--diagnostico", "--diagnóstico", "--diag"):
            return cmd_diagnostico()
        if op in ("--ajuda", "--help", "-h"):
            print(AJUDA)
            return
        if op in ("--versao", "--version", "-v"):
            print(VERSAO_LONGA)
            return
        print("opção desconhecida: %s" % op, file=sys.stderr)
        print(AJUDA, file=sys.stderr)
        sys.exit(2)

    if not os.path.isdir(RAIZ):
        sys.exit("pasta a servir não existe: %s" % RAIZ)
    _garantir_dir()
    segredo()  # cria a chave antes de aceitar conexões

    httpd = ThreadingHTTPServer((HOST, PORTA), partial(Handler, directory=RAIZ))
    httpd.daemon_threads = True
    if DADOS_ALTERNATIVO:
        print("AVISO: o diretorio de estado preferido nao aceita escrita.", flush=True)
        print("       usando %s. O cadastro sobrevive a reinicio, mas pode se" % DADOS, flush=True)
        print("       perder numa atualizacao. Rode: sudo bash deploy/atualizar.sh", flush=True)
    n = len(ler_membros())
    print("lab.m3d.pro %s servindo %s em http://%s:%d (%d cadastro(s))"
          % (VERSAO_LONGA, RAIZ, HOST, PORTA, n), flush=True)
    if n == 0:
        print("MODO DE INSTALACAO: nenhuma conta ainda.", flush=True)
        print("Abra /inicio.html e entre sem senha para criar a conta de administrador.", flush=True)
        print("Enquanto isso, quem tiver o endereco pode fazer isso: conclua agora.", flush=True)
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        httpd.server_close()


if __name__ == "__main__":
    try:
        main()
    except BrokenPipeError:
        # alguém canalizou a saída para head, less e saiu antes do fim
        try:
            os.close(sys.stdout.fileno())
        except OSError:
            pass
        sys.exit(0)
