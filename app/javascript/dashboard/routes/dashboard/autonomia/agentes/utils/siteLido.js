// #3543 — o site colado na base é lido inteiro (a página colada e as outras do mesmo site, até TETO_DE_PAGINAS). Daqui
// saem só números e nomes; as frases são da tela (i18n).
//
// Contrato com o servidor. O que já existe e continua valendo:
//   fonte.reference           → o endereço que a pessoa colou (é ele que "Usar só a página que colei" lê);
//   fonte.metadata.progresso  → { pagina, total } enquanto lê ("Lendo a página 3 de 20…"). `total` é quantas VÃO ser
//                               lidas (no máximo o teto), nunca o que o sitemap tem. Sem total ainda: "Lendo…";
//   o cartão do teto          → o problema `paginas_de_fora` de Material::Problemas, com `fontes: [id do site]`. A tela
//                               acha o site pela id e lê o resto daqui.
// O que é novo, em fonte.metadata.site (o jbuilder repassa como está; ausente = site lido antes do #3543, que a tela
// mostra como sempre mostrou). O servidor grava `{ lidas: [] }` já ao criar o site, para o nome ser o domínio desde o
// "Lendo…" (sem isso, a linha mostra o endereço colado inteiro até ficar pronta):
//   lidas             [{ titulo, url }]  páginas lidas, na ordem da leitura (a colada primeiro);
//   total             número             páginas que achei no site (sitemap e links), lidas ou não, sem as nao_lidas;
//   teto              número             quantas leio de cada site (hoje 20);
//   de_fora           [{ titulo, url }]  achadas e não lidas por causa do teto de páginas ou do de tamanho (~300 mil
//                                        caracteres). Página que não foi aberta não tem título: a tela usa o caminho;
//   motivo_de_fora    'paginas' | 'tamanho'  qual teto deixou as de_fora de fora (sem ele, a tela deduz pela contagem);
//   caiu              [{ titulo, url }]  não abriram nesta leitura;
//   nao_lidas         [{ titulo, url, motivo }]  achadas e abertas, mas sem o que ler (#3665): o endereço não existe
//                                        ('nao_existe'), não é página ('nao_e_pagina'), manda para outro lugar
//                                        ('redireciona') ou a página não tem texto ('sem_texto'). Não contam no total;
//   nova_tentativa_em ISO 8601 ou null   quando as que caíram são lidas de novo, sozinhas;
//   desistiu          booleano           a nova tentativa também falhou: a tela mostra o cartão (antes, só o relógio);
//   so_a_colada       booleano           a pessoa escolheu "Usar só a página que colei";
//   so_achei_esta     booleano           o site não tem outra página além da colada;
//   continua_de       id ou null         este site é o "Ler as que faltaram" de outro (nome "· mais N páginas").
// Quando existe a continuação, o servidor deixa de mandar o `paginas_de_fora` do site de origem (a tela só esconde o
// cartão enquanto a gaveta está aberta).
// Pedidos novos (a API de hoje ignora o parâmetro e faz o que já fazia):
//   "Ler as que faltaram" → POST sources com source[continua_de] = id do site: um material novo só com as de_fora;
//   "Usar só a página que colei" / "Ler o site todo" → POST sources/:id/resync com so_a_colada = true / false.

export const TETO_DE_PAGINAS = 20;
// Quantas páginas de fora o cartão do teto nomeia; o resto vira "e mais N".
export const MAX_DE_FORA_NO_CARTAO = 5;

const WWW = 'www.';
// O mesmo teste do ehSite de utils/pagina.js (que importa daqui o nome curto).
const ehSite = fonte => fonte?.source_type === 'link';

// "https://www.hub2you.ai/planos?utm_source=ig" → "hub2you.ai". Lido pelo URL do navegador, sem expressão regular.
export const dominioDoSite = endereco => {
  try {
    const { hostname } = new URL(endereco);
    return hostname.startsWith(WWW) ? hostname.slice(WWW.length) : hostname;
  } catch {
    return endereco || '';
  }
};

// #3675 — "https://www.loja.com.br/precos/?utm_source=ig" → "loja.com.br/precos": o site que não foi lido inteiro (não
// deu para ler, ou foi lido antes do #3543) aparece sem https://, www nem ?utm=. O caminho fica, para duas páginas do
// mesmo site não virarem o mesmo nome. Pelo mesmo motivo a busca fica (`?page_id=2` e `?page_id=5` são páginas
// diferentes); só saem as marcas de campanha, que não mudam a página.
const MARCAS_DE_CAMPANHA = ['fbclid', 'gclid'];
const ehMarcaDeCampanha = nome =>
  nome.startsWith('utm_') || MARCAS_DE_CAMPANHA.includes(nome);
export const enderecoCurto = endereco => {
  try {
    const { pathname, searchParams } = new URL(endereco);
    const caminho = pathname.endsWith('/') ? pathname.slice(0, -1) : pathname;
    const busca = new URLSearchParams(
      [...searchParams].filter(([nome]) => !ehMarcaDeCampanha(nome))
    ).toString();
    return `${dominioDoSite(endereco)}${caminho}${busca ? `?${busca}` : ''}`;
  } catch {
    return endereco || '';
  }
};

// A última parte do caminho como está, sem inventar maiúscula (ajuste 4 do Rodrigo, 10/12/2026):
// "/blog/whatsapp-oficial" → "whatsapp-oficial". O mesmo nome que o servidor dá à seção da página sem título.
const ultimaParteDe = url => {
  try {
    const partes = new URL(url).pathname.split('/').filter(Boolean);
    return decodeURIComponent(partes.at(-1) || '');
  } catch {
    return '';
  }
};

// O nome de uma página na lista: o título real dela (o <title> ou o h1, que o servidor lê) ou, sem ele, a última parte
// do endereço como está. A página inicial sem título fica com o domínio.
export const nomeDaPagina = pagina =>
  (pagina?.titulo || '').trim() ||
  ultimaParteDe(pagina?.url) ||
  dominioDoSite(pagina?.url);

const lista = valor => (Array.isArray(valor) ? valor : []);

// O site lido de uma fonte, já em números; null quando a fonte não é site ou foi lida antes do #3543.
export const siteLido = fonte => {
  const site = ehSite(fonte) ? fonte?.metadata?.site : null;
  if (!site) return null;
  const lidas = lista(site.lidas);
  const deFora = lista(site.de_fora);
  const caiu = lista(site.caiu);
  const teto = site.teto || TETO_DE_PAGINAS;
  return {
    dominio: dominioDoSite(fonte.reference || fonte.external_link),
    lidas,
    deFora,
    caiu,
    naoLidas: lista(site.nao_lidas),
    teto,
    total: Math.max(
      site.total || 0,
      lidas.length + deFora.length + caiu.length
    ),
    novaTentativaEm: site.nova_tentativa_em || null,
    desistiu: Boolean(site.desistiu),
    soAColada: Boolean(site.so_a_colada),
    soAcheiEsta: Boolean(site.so_achei_esta),
    continuaDe: site.continua_de || null,
    // Foi o teto de tamanho, e a frase não pode dizer "leio até 20". Sem o motivo do servidor, deduz: ficou de fora sem
    // chegar às 20 lidas (contando as que não abriram).
    peloTamanho: site.motivo_de_fora
      ? site.motivo_de_fora === 'tamanho'
      : deFora.length > 0 && lidas.length + caiu.length < teto,
  };
};

// O nome curto do material: o domínio. A contagem fica na linha de status ("Pronto · 20 de 34 páginas").
export const nomeDoSiteLido = fonte => siteLido(fonte)?.dominio || '';

// Quantas páginas lidas dá para abrir em "Ver as N páginas": mais de uma, e a pessoa não ficou só com a colada.
export const paginasParaVer = site =>
  site && !site.soAColada && site.lidas.length > 1 ? site.lidas.length : 0;

// Quantas páginas a linha de status conta ao lado do "Pronto" ("Pronto · 20 de 34 páginas"). Com página que não abriu,
// a linha já diz "11 de 12 páginas" no relógio, e o número não se repete.
export const contagemNaLinha = site =>
  site && !site.caiu.length ? paginasParaVer(site) : 0;

// A página que não abriu: '' (nenhuma), 'agendado' (a nova tentativa ainda vai acontecer, com hora), 'tentando' (passou
// da hora e o servidor ainda não disse como foi) ou 'desistiu' (a nova tentativa também falhou: aí vem o cartão, com as
// saídas). Passado o PRAZO_DA_NOVA_TENTATIVA_MS da hora sem notícia, a tela trata como 'desistiu': sem isso, a pessoa
// ficaria num "Estou tentando de novo" sem fim e sem saída. Sem hora marcada, também.
export const CAIU = {
  AGENDADO: 'agendado',
  TENTANDO: 'tentando',
  DESISTIU: 'desistiu',
};
export const PRAZO_DA_NOVA_TENTATIVA_MS = 30 * 60 * 1000;
export const estadoDoCaiu = (site, agora = Date.now()) => {
  if (!site?.caiu.length) return '';
  const hora = Date.parse(site.novaTentativaEm || '');
  if (site.desistiu || Number.isNaN(hora)) return CAIU.DESISTIU;
  const momento = Number(agora);
  if (hora > momento) return CAIU.AGENDADO;
  return momento - hora < PRAZO_DA_NOVA_TENTATIVA_MS
    ? CAIU.TENTANDO
    : CAIU.DESISTIU;
};

// O cartão `site_caiu` de cada site pronto cuja página não abriu nem na nova tentativa (ou cujo prazo passou sem notícia):
// a tela monta, o servidor não manda. Uma função só para a gaveta (os cartões) e a página ("N coisas precisam de você"),
// para as duas contarem igual.
export const sitesQueCairamDeNovo = (fontes, agora = Date.now()) =>
  (fontes || []).flatMap(fonte => {
    const lido = fonte.status === 'ready' && siteLido(fonte);
    if (!lido || estadoDoCaiu(lido, agora) !== CAIU.DESISTIU) return [];
    return [
      {
        id: `site-caiu-${fonte.id}`,
        tipo: 'site_caiu',
        fontes: [fonte.id],
        site: lido,
      },
    ];
  });

// Os sites que já têm a continuação ("Ler as que faltaram") na lista: a linha deles conta só as lidas ("20 páginas"), sem
// o "20 de 34", porque o resto já está sendo lido na linha nova.
export const continuadosNaLista = fontes =>
  new Set(
    (fontes || []).flatMap(fonte => {
      const origem = siteLido(fonte)?.continuaDe;
      return origem ? [origem] : [];
    })
  );

// As páginas de fora que o cartão nomeia e quantas sobram ("e mais 9").
export const deForaNoCartao = (site, max = MAX_DE_FORA_NO_CARTAO) => {
  const deFora = site?.deFora || [];
  return {
    nomes: deFora.slice(0, max).map(nomeDaPagina),
    mais: Math.max(deFora.length - max, 0),
  };
};

// "Usar só a página que colei" só faz sentido quando há outras para deixar; "Ler o site todo" desfaz. A continuação
// ("Ler as que faltaram") não tem página colada: ela está no site de origem.
export const podeUsarSoAColada = site =>
  Boolean(site) && !site.soAColada && !site.continuaDe && site.lidas.length > 1;
export const podeLerOSiteTodo = site => Boolean(site?.soAColada);
