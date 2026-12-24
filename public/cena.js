/* Cena ilustrada do acesso: território com rede pulsando, frasco enchendo,
   serpente que se desenha e um voo cruzando o mapa.
   Sem dependências. Respeita prefers-reduced-motion. */
(function () {
  "use strict";

  var CALMO = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  var NOS = [
    { x: 128, y: 196, r: 7,  t: 0.0, rot: "Ponto de antiveneno" },
    { x: 212, y: 132, r: 6,  t: 0.5, rot: "Base comunitária" },
    { x: 296, y: 224, r: 10, t: 0.2, rot: "Ponto sentinela" },
    { x: 372, y: 148, r: 6,  t: 0.8, rot: "Base aérea" },
    { x: 404, y: 252, r: 7,  t: 1.1, rot: "Polo regional" },
    { x: 196, y: 286, r: 6,  t: 1.4, rot: "Posto rural" }
  ];
  var LIGACOES = [[2,0],[2,1],[2,3],[2,4],[2,5],[1,3]];

  function el(nome, attrs, filhos) {
    var n = document.createElementNS("http://www.w3.org/2000/svg", nome);
    for (var k in attrs) if (attrs[k] !== undefined && attrs[k] !== null) n.setAttribute(k, attrs[k]);
    (filhos || []).forEach(function (f) { n.appendChild(f); });
    return n;
  }
  function anim(attrs) { return el("animate", attrs); }

  function montar(alvo) {
    var svg = el("svg", {
      viewBox: "0 0 520 400", role: "img",
      "aria-label": "Ilustração da rede de pontos de antiveneno, com um frasco de soro e um voo de apoio cruzando o território"
    });

    // ---- contorno do território, que se desenha
    var contorno = "M62 118 Q150 62 268 76 Q392 90 460 150 Q486 228 440 300 Q350 360 232 346 Q118 330 70 258 Q46 186 62 118z";
    var terr = el("path", { d: contorno, fill: "rgba(15,157,110,.055)", stroke: "#9ccfba",
      "stroke-width": "1.6", "stroke-dasharray": "1400", "stroke-dashoffset": CALMO ? "0" : "1400" });
    if (!CALMO) terr.appendChild(anim({ attributeName: "stroke-dashoffset", from: "1400", to: "0",
      dur: "2s", fill: "freeze", calcMode: "spline", keySplines: ".2 .7 .3 1", keyTimes: "0;1", values: "1400;0" }));
    svg.appendChild(terr);

    // ---- grade discreta
    var grade = el("g", { stroke: "#cfe6da", "stroke-width": ".8", opacity: ".55" });
    for (var i = 1; i < 5; i++) grade.appendChild(el("line", { x1: 62, x2: 470, y1: 76 + i * 56, y2: 76 + i * 56 }));
    for (var j = 1; j < 6; j++) grade.appendChild(el("line", { y1: 70, y2: 350, x1: 62 + j * 68, x2: 62 + j * 68 }));
    svg.appendChild(grade);

    // ---- ligações entre os nós, com fluxo
    var gl = el("g", { fill: "none", stroke: "#53b893", "stroke-width": "1.4", "stroke-dasharray": "5 7", opacity: ".8" });
    LIGACOES.forEach(function (par, k) {
      var a = NOS[par[0]], b = NOS[par[1]];
      var l = el("line", { x1: a.x, y1: a.y, x2: b.x, y2: b.y });
      if (!CALMO) l.appendChild(anim({ attributeName: "stroke-dashoffset", from: "24", to: "0",
        dur: (2.6 + k * 0.25) + "s", repeatCount: "indefinite" }));
      gl.appendChild(l);
    });
    svg.appendChild(gl);

    // ---- nós, com halo pulsando
    NOS.forEach(function (n) {
      var g = el("g");
      var halo = el("circle", { cx: n.x, cy: n.y, r: n.r, fill: "#0f9d6e", opacity: ".3" });
      if (!CALMO) {
        halo.appendChild(anim({ attributeName: "r", values: n.r + ";" + (n.r + 15) + ";" + n.r,
          dur: "3.1s", begin: n.t + "s", repeatCount: "indefinite" }));
        halo.appendChild(anim({ attributeName: "opacity", values: ".32;0;.32",
          dur: "3.1s", begin: n.t + "s", repeatCount: "indefinite" }));
      }
      var ponto = el("circle", { cx: n.x, cy: n.y, r: CALMO ? n.r : 0,
        fill: n.r >= 10 ? "#0a7a55" : "#0f9d6e", stroke: "#fff", "stroke-width": "2" });
      if (!CALMO) ponto.appendChild(anim({ attributeName: "r", from: "0", to: n.r,
        dur: ".5s", begin: (0.5 + n.t) + "s", fill: "freeze" }));
      g.appendChild(halo); g.appendChild(ponto);
      g.appendChild(el("title", {}, [])).textContent = n.rot;
      svg.appendChild(g);
    });

    // ---- rota de voo e a aeronave
    var rota = "M296 224 C 330 176, 358 158, 372 148";
    svg.appendChild(el("path", { d: rota, fill: "none", stroke: "#0ea3b5", "stroke-width": "1.5",
      "stroke-dasharray": "3 5", opacity: ".75" }));
    var voo = el("g");
    voo.appendChild(el("circle", { r: "5", fill: "#0ea3b5" }));
    voo.appendChild(el("circle", { r: "11", fill: "#0ea3b5", opacity: ".2" }));
    if (!CALMO) {
      var mp = el("animateMotion", { dur: "4.4s", repeatCount: "indefinite", keyPoints: "0;1;1",
        keyTimes: "0;.55;1", calcMode: "linear", rotate: "auto" });
      mp.appendChild(el("mpath", { href: "#rota-voo" }));
      voo.appendChild(mp);
    } else {
      voo.setAttribute("transform", "translate(372,148)");
    }
    svg.appendChild(el("path", { id: "rota-voo", d: rota, fill: "none", stroke: "none" }));
    svg.appendChild(voo);

    // ---- frasco em primeiro plano
    var fr = el("g", { transform: "translate(372,240)" });
    fr.appendChild(el("ellipse", { cx: "30", cy: "118", rx: "52", ry: "9", fill: "#0a7a55", opacity: ".1" }));
    var corpo = "M18 8 h24 v30 l22 46 a16 16 0 0 1 -14 24 h-40 a16 16 0 0 1 -14 -24 l22 -46 z";
    fr.appendChild(el("path", { d: corpo, fill: "#fff", opacity: ".72" }));

    var recorte = el("clipPath", { id: "dentro-frasco" });
    recorte.appendChild(el("path", { d: corpo }));
    fr.appendChild(recorte);

    var liquido = el("g", { "clip-path": "url(#dentro-frasco)" });
    var nivel = el("rect", { id: "nivel-soro", x: "-14", y: CALMO ? "62" : "112", width: "90", height: "120", fill: "#17b57f", opacity: ".82" });
    if (!CALMO) nivel.appendChild(anim({ attributeName: "y", from: "112", to: "62", dur: "1.5s", begin: ".7s", fill: "freeze" }));
    liquido.appendChild(nivel);
    // bolhas subindo
    [[14, 2.6, 0], [30, 3.3, .9], [44, 2.9, 1.7]].forEach(function (b) {
      var bo = el("circle", { cx: b[0], cy: "108", r: "2.6", fill: "#fff", opacity: ".55" });
      if (!CALMO) {
        bo.appendChild(anim({ attributeName: "cy", values: "108;64", dur: b[1] + "s", begin: b[2] + "s", repeatCount: "indefinite" }));
        bo.appendChild(anim({ attributeName: "opacity", values: "0;.6;0", dur: b[1] + "s", begin: b[2] + "s", repeatCount: "indefinite" }));
      }
      liquido.appendChild(bo);
    });
    fr.appendChild(liquido);
    fr.appendChild(el("path", { d: corpo, fill: "none", stroke: "#0a7a55", "stroke-width": "2.4", "stroke-linejoin": "round" }));
    fr.appendChild(el("rect", { x: "14", y: "2", width: "32", height: "8", rx: "4", fill: "#0a7a55" }));
    svg.appendChild(fr);

    // ---- serpente que se desenha em volta
    var cobra = "M352 196 C 300 180, 286 226, 322 238 C 362 251, 384 288, 352 312 C 326 331, 300 324, 288 310";
    var sc = el("path", { d: cobra, fill: "none", stroke: "#0a7a55", "stroke-width": "6.5", "stroke-linecap": "round",
      "stroke-dasharray": "360", "stroke-dashoffset": CALMO ? "0" : "360", opacity: ".92" });
    if (!CALMO) sc.appendChild(anim({ attributeName: "stroke-dashoffset", from: "360", to: "0", dur: "1.9s", begin: ".3s", fill: "freeze" }));
    svg.appendChild(sc);
    var cabeca = el("g", { opacity: CALMO ? "1" : "0" });
    cabeca.appendChild(el("circle", { cx: "288", cy: "310", r: "7", fill: "#0a7a55" }));
    cabeca.appendChild(el("circle", { cx: "285", cy: "308", r: "1.7", fill: "#eafaf2" }));
    cabeca.appendChild(el("path", { d: "M282 313 l-11 4 m11 -4 l-10 -1", stroke: "#0a7a55", "stroke-width": "1.6", "stroke-linecap": "round" }));
    if (!CALMO) cabeca.appendChild(anim({ attributeName: "opacity", from: "0", to: "1", dur: ".4s", begin: "2.1s", fill: "freeze" }));
    svg.appendChild(cabeca);

    // ---- legenda do relógio
    var rel = el("g", { transform: "translate(74,330)", opacity: CALMO ? "1" : "0" });
    rel.appendChild(el("rect", { x: "0", y: "0", width: "168", height: "34", rx: "10", fill: "#fff", opacity: ".9", stroke: "#cfe0d6" }));
    var t1 = el("text", { x: "13", y: "15", "font-size": "10", fill: "#4e6c5d", "font-weight": "600" }); t1.textContent = "janela até a primeira ampola";
    var t2 = el("text", { x: "13", y: "27", "font-size": "10", fill: "#86a193" }); t2.textContent = "é o que a rede encurta";
    rel.appendChild(t1); rel.appendChild(t2);
    if (!CALMO) rel.appendChild(anim({ attributeName: "opacity", from: "0", to: "1", dur: ".6s", begin: "2.4s", fill: "freeze" }));
    svg.appendChild(rel);

    alvo.appendChild(svg);

    // ---- parallax suave com o mouse
    if (!CALMO && window.matchMedia("(pointer:fine)").matches) {
      var palco = alvo.closest(".palco") || alvo;
      palco.addEventListener("mousemove", function (e) {
        var r = palco.getBoundingClientRect();
        var dx = (e.clientX - r.left) / r.width - .5, dy = (e.clientY - r.top) / r.height - .5;
        svg.style.transform = "translate(" + (dx * 13).toFixed(1) + "px," + (dy * 10).toFixed(1) + "px)";
        fr.style.transform = "translate(" + (372 + dx * 9).toFixed(1) + "px," + (240 + dy * 7).toFixed(1) + "px)";
      });
      palco.addEventListener("mouseleave", function () {
        svg.style.transform = ""; fr.style.transform = "translate(372px,240px)";
      });
      svg.style.transition = fr.style.transition = "transform .35s cubic-bezier(.2,.7,.3,1)";
    }
  }

  function particulas(palco) {
    if (CALMO) return;
    for (var i = 0; i < 16; i++) {
      var p = document.createElement("i");
      p.className = "p";
      var t = 4 + Math.random() * 7;
      p.style.cssText = "left:" + (Math.random() * 100).toFixed(1) + "%;top:" + (55 + Math.random() * 45).toFixed(1) + "%;" +
        "width:" + (3 + Math.random() * 6).toFixed(1) + "px;height:" + (3 + Math.random() * 6).toFixed(1) + "px;" +
        "animation-duration:" + t.toFixed(1) + "s;animation-delay:" + (Math.random() * t).toFixed(1) + "s";
      palco.appendChild(p);
    }
  }

  /* Enche o frasco conforme a força da senha: 0 a 1 */
  window.encherFrasco = function (fracao) {
    var n = document.getElementById("nivel-soro");
    if (!n) return;
    var vazio = 112, cheio = 52;
    n.setAttribute("y", String(vazio - (vazio - cheio) * Math.max(0, Math.min(1, fracao))));
    n.style.transition = "y .4s cubic-bezier(.2,.8,.3,1)";
  };

  document.addEventListener("DOMContentLoaded", function () {
    var cena = document.querySelector(".cena");
    if (cena) montar(cena);
    var palco = document.querySelector(".palco");
    if (palco) particulas(palco);
  });
})();
