/* Faixa de sessão das ferramentas.
   Mostra quem está acessando e, para visitante, esconde o modo de
   administração. Carregue com <script src="sessao.js" defer></script>. */
(function () {
  "use strict";

  var CSS = '' +
    '#sessao-chip{position:fixed;right:14px;bottom:14px;z-index:9999;display:flex;align-items:center;gap:9px;' +
    'background:#fff;border:1px solid #e0ebe4;border-radius:999px;padding:6px 7px 6px 14px;' +
    'box-shadow:0 2px 6px rgba(16,40,31,.07),0 14px 34px -20px rgba(16,40,31,.45);' +
    'font:13px/1.3 ui-sans-serif,system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;color:#10281f;' +
    'opacity:0;transform:translateY(10px);transition:opacity .4s cubic-bezier(.2,.7,.3,1),transform .4s cubic-bezier(.2,.7,.3,1)}' +
    '#sessao-chip.ver{opacity:1;transform:none}' +
    '#sessao-chip .pt{width:8px;height:8px;border-radius:50%;flex:none}' +
    '#sessao-chip b{font-weight:650}' +
    '#sessao-chip a,#sessao-chip button{border:1px solid #cfe0d6;background:#f0f6f2;border-radius:999px;' +
    'padding:5px 12px;font-size:12.5px;cursor:pointer;color:#10281f;text-decoration:none;transition:.18s;font-weight:550}' +
    '#sessao-chip a:hover,#sessao-chip button:hover{border-color:#0f9d6e;color:#0a7a55;background:#e7f7f0}' +
    '#sessao-chip .forte{background:#0f9d6e;border-color:#0f9d6e;color:#fff}' +
    '#sessao-chip .forte:hover{background:#0a7a55;border-color:#0a7a55;color:#fff}' +
    '@media print{#sessao-chip{display:none!important}}' +
    '@media (max-width:560px){#sessao-chip{left:14px;right:14px;justify-content:space-between}}';

  function estilo() {
    var s = document.createElement("style");
    s.textContent = CSS;
    document.head.appendChild(s);
  }

  function chip(eu) {
    var d = document.createElement("div");
    d.id = "sessao-chip";
    var visitante = !eu || eu.papel === "visitante";
    if (visitante) {
      d.innerHTML = '<i class="pt" style="background:#86a193"></i><span>Visitante</span>' +
        '<a href="entrar.html?proximo=' + encodeURIComponent(location.pathname) + '" class="forte">Entrar</a>' +
        '<a href="cadastro.html">Cadastrar</a>';
    } else {
      var nome = (eu.nome || eu.email || "").split(" ")[0];
      d.innerHTML = '<i class="pt" style="background:#0f9d6e"></i><span><b>' + escapar(nome) + '</b>' +
        (eu.papel === "admin" ? " · admin" : " · membro") + '</span>' +
        (eu.papel === "admin" ? '<a href="admin.html">Membros</a>' : '') +
        '<button type="button" id="sessao-sair">Sair</button>';
    }
    document.body.appendChild(d);
    requestAnimationFrame(function () { d.classList.add("ver"); });

    var b = document.getElementById("sessao-sair");
    if (b) b.onclick = async function () {
      try { await fetch("api/sair", { method: "POST" }); } catch (e) {}
      location.reload();
    };
  }

  function escapar(s) {
    return String(s == null ? "" : s).replace(/[&<>"]/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c];
    });
  }

  /* Para visitante, o botão de Administração some da barra de modos.
     Isto é separação de interface, não barreira de segurança: os dados das
     ferramentas ficam no navegador de quem acessa, não no servidor. */
  function limitarVisitante() {
    function aplicar() {
      var b = document.querySelector('.modes button[data-mode="adm"]');
      if (b && b.style.display !== "none") {
        b.style.display = "none";
        var grupo = b.parentElement;
        if (grupo && !grupo.dataset.avisado) {
          grupo.dataset.avisado = "1";
          grupo.setAttribute("title", "O modo de administração é para membros");
        }
      }
    }
    aplicar();
    // as ferramentas redesenham a barra a cada troca de aba
    new MutationObserver(aplicar).observe(document.body, { childList: true, subtree: true });
  }

  document.addEventListener("DOMContentLoaded", async function () {
    estilo();
    var eu = null;
    try {
      var r = await fetch("api/eu", { headers: { "Accept": "application/json" } });
      if (r.ok) eu = await r.json();
    } catch (e) { /* servindo sem backend: trata como visitante */ }
    chip(eu);
    try {
      var est = await (await fetch("api/estado")).json();
      var c = document.getElementById("sessao-chip");
      if (c && est && est.versao) c.title = "lab.m3d.pro v" + est.versao +
        (est.commit ? " (" + est.commit + ")" : "");
    } catch (e) { /* sem backend */ }
    if (!eu || eu.papel === "visitante") limitarVisitante();
  });
})();
