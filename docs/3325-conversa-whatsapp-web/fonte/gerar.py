import html, os, sys
AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
from conteudo import *

REPO = "https://github.com/autonom-ia2/chat/issues/"
NUMS = ["3325", "3326", "3327", "3328", "3329", "3330", "3331", "3332", "3337", "2246", "1732", "1941", "2411", "2202", "1733", "1077"]
DOC = "/Users/rodrigosilva/dev/chat2you/docs/3325-conversa-whatsapp-web"

def t(s):
    partes = html.escape(s, quote=False).split("`")
    s = "".join(f"<code>{p}</code>" if i % 2 else p for i, p in enumerate(partes))
    for n in NUMS:
        s = s.replace(f"#{n}", f'<a href="{REPO}{n}">#{n}</a>')
    return s

def ul(itens, cls=""):
    return f'<ul class="{cls}">' + "".join(f"<li>{t(i)}</li>" for i in itens) + "</ul>"

def ol(itens, cls=""):
    return f'<ol class="{cls}">' + "".join(f"<li>{t(i)}</li>" for i in itens) + "</ol>"

def tabela(cab, linhas, cls=""):
    c = "".join(f'<th scope="col">{t(x)}</th>' for x in cab)
    l = "".join("<tr>" + "".join(f"<td>{t(x)}</td>" for x in lin) + "</tr>" for lin in linhas)
    return f'<div class="rola" tabindex="0"><table class="{cls}"><thead><tr>{c}</tr></thead><tbody>{l}</tbody></table></div>'

def dl(pares):
    return '<dl class="regras">' + "".join(f"<div><dt>{t(a)}</dt><dd>{t(b)}</dd></div>" for a, b in pares) + "</dl>"

RISCO1 = '<path d="M2 8.5 6 12.5 14 3.5"/>'
RISCO2 = '<path d="M2 8.5 6 12.5 14 3.5M9.5 12 10 12.5 18 3.5"/>'
RELOGIO = '<circle cx="9" cy="8" r="6"/><path d="M9 4.5V8l2.5 1.5"/>'
def tique(tipo):
    d = {"espera": RELOGIO, "fazendo": RELOGIO, "pr": RISCO1, "ar": RISCO2, "aceita": RISCO2}[tipo]
    return f'<svg class="tique {tipo}" viewBox="0 0 20 16" aria-hidden="true">{d}</svg>'

def estado(n):
    k = ESTADO.get(n, "espera")
    return f"{tique(k)} {NOME_ESTADO[k]}"

def etapa(e):
    iss = " ".join(t(i) for i in e["issues"])
    return f'''<article class="etapa" id="etapa-{e['n']}">
<header><span class="num">{e['n']}</span><div><h3>{t(e['titulo'])}</h3>
<p class="meta">{iss} <span>Tamanho: {e['tam'].lower()}</span> <span>Onde: {e['onde'].lower()}</span> <span>Tela nova: {e['tela'][0].lower() + e['tela'][1:]}</span></p></div>
<p class="estado">{estado(e['n'])}</p></header>
<p>{t(e['problema'])}</p>
<p class="entrega"><strong>Entrega.</strong> {t(e['entrega'])}</p>
<div class="duas"><section><h4>Critérios de aceite</h4>{ul(e['aceite'], 'caixas')}</section>
<section><h4>Não pode</h4>{ul(e['nao_pode'], 'proibido')}</section></div>
<dl class="ficha"><div><dt>Como provar</dt><dd>{t(e['prova'])}</dd></div><div><dt>Como voltar</dt><dd>{t(e['volta'])}</dd></div><div><dt>Depende de</dt><dd>{t(e['depende'])}</dd></div></dl>
<details><summary>Detalhe técnico</summary><p>{t(e['tecnico'])}</p></details>
</article>'''

NAV = [("resumo", "Resumo"), ("ordem", "Ordem"), ("decisoes", "Decisões"), ("etapas", "Etapas"), ("aceite", "Termos de aceite"), ("regressao", "Regressão proibida"), ("revisao", "Revisão"), ("orquestracao", "Orquestração"), ("provas", "Provas")]
css = open(os.path.join(AQUI, "estilo.css")).read()
corpo = f'''<a class="pular" href="#resumo">Ir para o conteúdo</a>
<header class="topo"><div class="miolo">
<p class="epico"><a href="{REPO}3325">Épico #3325</a> · chat2you · 03/12/2026</p>
<h1>Atender pelo painel sem voltar ao WhatsApp Web</h1>
<p class="lide">{t(RESULTADO)}</p>
<p class="situacao">{tique('fazendo')} {t(SITUACAO)}</p>
</div></header>
<nav aria-label="Partes do plano"><div class="miolo">{"".join(f'<a href="#{i}">{n}</a>' for i, n in NAV)}</div></nav>
<main class="miolo">
<section id="resumo"><h2>Resumo</h2>{"".join(f"<p>{t(p)}</p>" for p in PROBLEMA)}
<h3>Fora deste épico</h3>{ul(FORA)}</section>
<section id="ordem"><h2>Ordem das etapas</h2>
<p>A prioridade do Rodrigo é período desconectado, lista recebida, não lida, desenhar na imagem e marcar em grupo. As etapas 1 a 4 vêm antes porque protegem o que já roda ou preparam a importação.</p>
<div class="rola" tabindex="0"><table class="ordem"><thead><tr><th scope="col">Etapa</th><th scope="col">Entrega</th><th scope="col">Issue</th><th scope="col">Tamanho</th><th scope="col">Situação</th></tr></thead><tbody>{"".join(f'<tr><td class="n">{e["n"]}</td><td><a href="#etapa-{e["n"]}">{t(e["titulo"])}</a></td><td>{" ".join(t(i) for i in e["issues"])}</td><td>{e["tam"]}</td><td class="sit">{estado(e["n"])}</td></tr>' for e in ETAPAS)}</tbody></table></div>
<p class="legenda"><span>{tique('espera')} Não começou</span><span>{tique('fazendo')} Em andamento</span><span>{tique('pr')} PR aberto</span><span>{tique('ar')} No ar</span><span>{tique('aceita')} Aceita pelo Rodrigo</span></p></section>
<section id="decisoes"><h2>Decisões de produto</h2><p>Aprovadas pelo Rodrigo em 03/12/2026.</p>
{tabela(["Assunto", "Decisão", "Por quê"], DECISOES)}</section>
<section id="etapas"><h2>Etapas</h2>{"".join(etapa(e) for e in ETAPAS)}</section>
<section id="aceite"><h2>Termos de aceite</h2>{dl(ACEITE_REGRAS)}
<h3>Roteiro do aceite final</h3><p>O épico só fecha quando este roteiro passar inteiro em produção. As cenas usam caixas e números internos. Usar caixa de cliente exige OK próprio.</p>{ol(ACEITE_FINAL)}</section>
<section id="regressao"><h2>Regressão proibida</h2><p class="lei">{t(REGRESSAO_LEI)}</p>{ol(REGRESSAO_REGRAS)}
<h3>O que precisa continuar igual</h3><p>Cada linha é conferida antes do merge e depois do deploy das etapas indicadas.</p>
{tabela(["Comportamento protegido", "Etapas que conferem"], REGRESSAO_MATRIZ, "matriz")}</section>
<section id="revisao"><h2>Regras de revisão</h2>{dl(REVISAO_REGRAS)}
<h3>Gravidade</h3>{tabela(["Nível", "O que é", "Efeito"], GRAVIDADE)}
<h3>Lista do revisor</h3>{ul(CHECKLIST, 'caixas')}</section>
<section id="orquestracao"><h2>Orquestração</h2><h3>Quem faz o quê</h3>{dl(PAPEIS)}
<h3>Portões de cada etapa</h3><p>Uma etapa só passa ao portão seguinte com o anterior cumprido.</p><ol class="portoes">{"".join(f"<li><strong>{t(a)}</strong><span>{t(b)}</span></li>" for a, b in PORTOES)}</ol>
<h3>Regras de execução</h3>{ul(ORQ_REGRAS)}
<h3>O que pede OK do Rodrigo</h3><p>O pedido vai completo à Orquestração Ultra, e o OK é dado na sessão dela.</p>{tabela(["Ação", "Pede OK?"], OKS)}
<h3>Quando parar e chamar o Rodrigo</h3>{ul(PARADAS)}</section>
<section id="provas"><h2>O que já sabemos e o que falta provar</h2><h3>Já provado</h3>{ul(PROVADO)}
<h3>Falta provar</h3>{tabela(["Pergunta", "Etapa", "Como descobrir"], FALTA)}
<h3>Histórico do plano</h3>{tabela(["Data", "O que mudou"], HISTORICO)}</section>
</main>'''
TIT = "Painel sem WhatsApp Web"
cabeca = f'''<title>{TIT}</title>
<meta name="claude:viewport-fit-sides" content="cover">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Figtree:wght@400;500;600;700&family=Bricolage+Grotesque:wght@600;700&display=swap">
<style>
{css}</style>'''
open(os.path.join(AQUI, "painel-sem-whatsapp-web.html"), "w").write(cabeca + "\n" + corpo + "\n")
os.makedirs(DOC, exist_ok=True)
open(os.path.join(DOC, "PLANO-EPICO.html"), "w").write(f'<!doctype html>\n<html lang="pt-BR">\n<head>\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">\n{cabeca}\n</head>\n<body>\n{corpo}\n</body>\n</html>\n')

# Espelho em Markdown para a Issue
def mt(cab, lin):
    return "\n".join(["| " + " | ".join(cab) + " |", "|" + "---|" * len(cab)] + ["| " + " | ".join(l) + " |" for l in lin])
def ml(x, m="- "): return "\n".join(m + i for i in x)
def mn(x): return "\n".join(f"{i}. {v}" for i, v in enumerate(x, 1))
def mp(x): return "\n".join(f"- **{a}:** {b}" for a, b in x)
m = [RESULTADO, "", f"**Situação:** {SITUACAO}", "", *PROBLEMA, "",
 "A versão em página fica em `docs/3325-conversa-whatsapp-web/PLANO-EPICO.html` e entra no repositório com o PR da etapa 1.", "",
 "## Etapas", "Prioridade do Rodrigo: período desconectado, lista recebida, não lida, desenhar na imagem, marcar em grupo. As etapas 1 a 4 protegem o que já roda ou preparam a importação.", "",
 *[f"- [{'x' if ESTADO.get(e['n']) == 'aceita' else ' '}] **{e['n']}. {e['titulo']}** ({', '.join(e['issues'])}), {e['tam'].lower()}. {NOME_ESTADO[ESTADO.get(e['n'], 'espera')]}" for e in ETAPAS], "",
 "## Fora deste épico", ml(FORA), "", "## Decisões de produto", "Aprovadas pelo Rodrigo em 03/12/2026.", "", mt(["Assunto", "Decisão", "Por quê"], DECISOES), "", "## Detalhe de cada etapa"]
for e in ETAPAS:
    m += [f"<details><summary><b>Etapa {e['n']}. {html.escape(e['titulo'])}</b></summary>", "", e["problema"], "", f"**Entrega:** {e['entrega']}", "", "**Critérios de aceite**", ml(e["aceite"], "- [ ] "), "", "**Não pode**", ml(e["nao_pode"]), "", f"**Como provar:** {e['prova']}", "", f"**Como voltar:** {e['volta']}", "", f"**Depende de:** {e['depende']}", "", f"**Detalhe técnico:** {e['tecnico']}", "", "</details>", ""]
m += ["## Termos de aceite", mp(ACEITE_REGRAS), "", "**Roteiro do aceite final**, em produção, com caixas e números internos:", "", mn(ACEITE_FINAL), "",
 "## Regressão proibida", f"**{REGRESSAO_LEI}**", "", mn(REGRESSAO_REGRAS), "", mt(["Comportamento protegido", "Etapas que conferem"], REGRESSAO_MATRIZ), "",
 "## Regras de revisão", mp(REVISAO_REGRAS), "", mt(["Nível", "O que é", "Efeito"], GRAVIDADE), "", "**Lista do revisor**", ml(CHECKLIST), "",
 "## Orquestração", mp(PAPEIS), "", "**Portões de cada etapa**", "", "\n".join(f"{i}. **{a}:** {b}" for i, (a, b) in enumerate(PORTOES, 1)), "", "**Regras de execução**", ml(ORQ_REGRAS), "", mt(["Ação", "Pede OK do Rodrigo?"], OKS), "", "**Quando parar e chamar o Rodrigo**", ml(PARADAS), "",
 "## Provas", "**Já provado**", ml(PROVADO), "", "**Falta provar**", "", mt(["Pergunta", "Etapa", "Como descobrir"], FALTA), "", "## Histórico do plano", mt(["Data", "O que mudou"], HISTORICO)]
md = "\n".join(m) + "\n"
open(os.path.join(AQUI, "epico.md"), "w").write(md)
print("markdown", len(md), "caracteres; etapas", len(ETAPAS), "; critérios", sum(len(e["aceite"]) for e in ETAPAS), "; matriz", len(REGRESSAO_MATRIZ))
