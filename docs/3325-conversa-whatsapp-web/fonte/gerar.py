import html, os, sys
AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
from conteudo import *

REPO = "https://github.com/autonom-ia2/chat/issues/"
DOC = os.path.dirname(AQUI)

def links(s):
    # Troca cada #NNNN por link para a Issue/PR, lendo os dígitos depois do "#".
    saida, i = [], 0
    while i < len(s):
        j = i + 1
        while s[i] == "#" and j < len(s) and s[j].isdigit():
            j += 1
        if j - i > 1:
            saida.append(f'<a href="{REPO}{s[i + 1:j]}">{s[i:j]}</a>')
            i = j
        else:
            saida.append(s[i])
            i += 1
    return "".join(saida)

def t(s):
    partes = html.escape(s, quote=False).split("`")
    return "".join(f"<code>{p}</code>" if i % 2 else links(p) for i, p in enumerate(partes))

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
    k, rotulo, _ = ONDE[n]
    return f"{tique(k)} {rotulo}"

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

NAV = [("onde", "Onde estamos"), ("resumo", "Resumo"), ("decisoes", "Decisões"), ("etapas", "Etapas"), ("aceite", "Termos de aceite"), ("regressao", "Regressão proibida"), ("historico", "Histórico")]
css = open(os.path.join(AQUI, "estilo.css")).read()
linhas_onde = "".join(f'<tr><td class="n">{e["n"]}</td><td><a href="#etapa-{e["n"]}">{t(e["titulo"])}</a></td><td>{" ".join(t(i) for i in e["issues"])}</td><td class="sit">{estado(e["n"])}</td><td>{t(ONDE[e["n"]][2])}</td></tr>' for e in ETAPAS)
corpo = f'''<a class="pular" href="#onde">Ir para o conteúdo</a>
<header class="topo"><div class="miolo">
<p class="epico"><a href="{REPO}3325">Épico #3325</a> · chat2you · atualizado em {ATUALIZADO}</p>
<h1>Atender pelo painel sem voltar ao WhatsApp Web</h1>
<p class="lide">{t(RESULTADO)}</p>
<p class="situacao">{tique('aceita' if all(v[0] == 'aceita' for v in ONDE.values()) else 'ar')} <span>{t(SITUACAO)}</span></p>
</div></header>
<nav aria-label="Partes do plano"><div class="miolo">{"".join(f'<a href="#{i}">{n}</a>' for i, n in NAV)}</div></nav>
<main class="miolo">
<section id="onde"><h2>Onde estamos</h2>
<p>Versão pública e curta do plano. A operação do dia fica fora do repositório.</p>
<div class="rola" tabindex="0"><table class="ordem"><thead><tr><th scope="col">Etapa</th><th scope="col">Entrega</th><th scope="col">Issue</th><th scope="col">Situação</th><th scope="col">O que falta</th></tr></thead><tbody>{linhas_onde}</tbody></table></div>
<p class="legenda"><span>{tique('ar')} No ar</span><span>{tique('aceita')} Aceita pelo Rodrigo ou feita</span></p>
<h3>Defeitos achados no caminho</h3>
<p>Apareceram nas revisões e nas conferências em produção. Entraram no épico para ninguém precisar voltar ao celular por causa deles.</p>
{tabela(["Defeito", "Issue", "Situação"], DEFEITOS)}</section>
<section id="resumo"><h2>Resumo</h2>{"".join(f"<p>{t(p)}</p>" for p in PROBLEMA)}
<h3>Fora deste épico</h3>{ul(FORA)}</section>
<section id="decisoes"><h2>Decisões de produto</h2><p>Aprovadas pelo Rodrigo em 03/12/2026.</p>
{tabela(["Assunto", "Decisão", "Por quê"], DECISOES)}</section>
<section id="etapas"><h2>Etapas</h2>{"".join(etapa(e) for e in ETAPAS)}</section>
<section id="aceite"><h2>Termos de aceite</h2>{dl(ACEITE_REGRAS)}
<h3>Roteiro do aceite final</h3><p>O épico só fecha quando este roteiro passar inteiro em produção. As cenas usam caixas e números internos. Usar caixa de cliente exige OK próprio.</p>{ol(ACEITE_FINAL)}</section>
<section id="regressao"><h2>Regressão proibida</h2><p class="lei">{t(REGRESSAO_LEI)}</p>{ol(REGRESSAO_REGRAS)}
<h3>O que precisa continuar igual</h3><p>Cada linha é conferida antes do merge e depois do deploy das etapas indicadas.</p>
{tabela(["Comportamento protegido", "Etapas que conferem"], REGRESSAO_MATRIZ, "matriz")}</section>
<section id="historico"><h2>Histórico</h2>{tabela(["Data", "O que mudou"], HISTORICO)}</section>
</main>'''
TIT = "Painel sem WhatsApp Web"
cabeca = f'''<title>{TIT}</title>
<meta name="claude:viewport-fit-sides" content="cover">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Figtree:wght@400;500;600;700&family=Bricolage+Grotesque:wght@600;700&display=swap">
<style>
{css}</style>'''
open(os.path.join(DOC, "PLANO-EPICO.html"), "w").write(f'<!doctype html>\n<html lang="pt-BR">\n<head>\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">\n{cabeca}\n</head>\n<body>\n{corpo}\n</body>\n</html>\n')
print("PLANO-EPICO.html:", len(ETAPAS), "etapas,", sum(len(e["aceite"]) for e in ETAPAS), "critérios,", len(DEFEITOS), "defeitos,", len(REGRESSAO_MATRIZ), "linhas na matriz")
